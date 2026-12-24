# Crash reports go to Sentry (docs/requirements.md, "Monitoring and analytics"): errors nobody caught, in a request
# or a job, and the ones the code caught and reported with `Rails.error.report`. Off unless SENTRY_DSN is set: then
# the library isn't even loaded. ErrorLog writes to the log either way.
#
# A report says what kind of error it was and where in the code, and nothing about anybody: an error's sentence can
# hold a name, an email or what an outside service answered, and what it was about can be an account's id. Both are
# in the server's log, found by the report's time.
#
# Only so many leave in an hour (Limit), so an error that repeats doesn't use up the month's.
class CrashReports
  SAYS = %i[os runtime].freeze

  def self.start(dsn)
    return if dsn.blank?

    require "sentry-ruby"
    Sentry.init do |config|
      config.dsn = dsn.strip
      config.environment = ENV["HICOACH_STAGING"] == "1" ? "staging" : Rails.env
      config.release = ENV["K_REVISION"] # the name Cloud Run gives each deploy
      config.sdk_logger = Rails.logger
      limit = Limit.new
      config.before_send = ->(event, _hint) { limit.let_through(event) && plain(event) }
      # Nothing else of Sentry's: no headers added to HiCoach's calls to other services, no visits counted, no
      # trail of what happened before, no list of gems, no server name, no source lines.
      config.enabled_patches = []
      config.propagate_traces = false
      config.auto_session_tracking = false
      config.send_client_reports = false
      config.skip_rake_integration = true
      config.send_modules = false
      config.server_name = nil
      config.context_lines = nil
    end
    Rails.error.subscribe(new)
  rescue URI::InvalidURIError
    Rails.logger.error("Crash reports are off: SENTRY_DSN isn't an address from Sentry.")
  end

  # What one process sends in an hour. The first report sent after some were left out says how many, in its
  # "left_out" tag. The log has every one of them.
  # shortcut: each process counts for itself, so four servers can send four times this; count in the database if
  # the month's reports still run out.
  class Limit
    # Of the same error: the same kind, from the same line of HiCoach's code.
    SAME = 3
    # Of all errors together, as many as one run of the app sends (mobile/lib/core/crash_reports.dart).
    ALL = 20

    def initialize
      @lock = Mutex.new
      @sent = Hash.new(0)
      @left_out = Hash.new(0)
    end

    # The event, or nil when it has to stay behind.
    def let_through(event)
      error = same(event)
      left_out = @lock.synchronize { count(error) } or return
      event.tags = event.tags.merge(left_out: left_out) if left_out.positive?
      event
    end

    private

    # How many of this error were left out since the last one sent; nil when this one is left out too.
    def count(error)
      now = Time.current
      if @ends_at.nil? || now >= @ends_at
        @sent.clear
        @ends_at = now + 1.hour
      end
      if @sent[error] < SAME && @sent.values.sum < ALL
        @sent[error] += 1
        return @left_out.delete(error).to_i
      end

      @left_out[error] += 1
      Rails.logger.warn("Crash reports: enough sent this hour, so #{error} is only in this log until #{@ends_at.in_time_zone.iso8601}.") if @left_out[error] == 1
      nil
    end

    # "KeyError at app/services/credits/settle.rb:41"
    def same(event)
      error = event.exception.values.last
      frames = error.stacktrace&.frames.to_a
      frame = frames.reverse.find(&:in_app) || frames.last
      "#{error.type} at #{frame&.filename}:#{frame&.lineno}"
    end
  end

  # The last step before a report leaves. If it fails, Sentry's library drops the report.
  def self.plain(event)
    event.exception.values.each { |error| error.value = nil }
    event.message = nil
    event.user = nil
    event.extra = nil
    event.breadcrumbs = nil
    event.contexts = event.contexts.slice(*SAYS)
    event.dynamic_sampling_context = nil
    event
  end

  def report(error, handled:, severity:, context:, source: nil)
    Sentry.with_scope do |scope|
      scope.set_level(severity)
      scope.set_transaction_name(where(context))
      # The names of what it was about ("credit_not_paid_back"), never the values.
      scope.set_tags({ source: source, about: (context.keys - %i[controller job]).join(", ").presence }.compact)
      Sentry.capture_exception(error, hint: { mechanism: Sentry::Mechanism.new(type: "rails", handled: handled) })
    end
  end

  private

  # Rails puts the controller or the job at work in the context.
  def where(context)
    if context[:controller].respond_to?(:action_name)
      "#{context[:controller].class}##{context[:controller].action_name}"
    elsif context[:job]
      context[:job].class.name
    end
  end
end

CrashReports.start(ENV["SENTRY_DSN"])
