# Crash reports go to Sentry (docs/requirements.md, "Monitoring and analytics"): errors nobody caught, in a request
# or a job, and the ones the code caught and reported with `Rails.error.report`. Off unless SENTRY_DSN is set: then
# the library isn't even loaded. ErrorLog writes to the log either way.
#
# A report says what kind of error it was and where in the code, and nothing about anybody: an error's sentence can
# hold a name, an email or what an outside service answered, and what it was about can be an account's id. Both are
# in the "Error report:" line of the log, found by the report's time.
# shortcut: every report is sent, so an error that repeats each minute can use up the Sentry plan; set sample_rate then.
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
      config.before_send = ->(event, _hint) { plain(event) }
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
