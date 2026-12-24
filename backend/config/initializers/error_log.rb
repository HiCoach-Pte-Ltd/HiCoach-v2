# A problem the code caught and carried on from is reported with `Rails.error.report(e, handled: true)`.
# One nobody caught, in a page or a job, Rails reports itself. This writes each one to the log as one
# line that starts "Error report:", where Cloud Logging keeps it, staff can search for it and an alert
# emails them (docs/deploy/live.md, "Watching it"). A job that fails for good would otherwise tell nobody.
# Sentry gets the same reports, without their words, when it is on (crash_reports.rb).
class ErrorLog
  LEVELS = { error: :error, warning: :warn, info: :info }.freeze

  def report(error, handled:, severity:, context:, source: nil)
    Rails.logger.public_send(LEVELS.fetch(severity, :error),
      "Error report: #{error.class}: #{error.message} context=#{plain(context).to_json} at=#{error.backtrace&.first}")
  end

  private

  # Rails adds the controller or the job to the context, and such an object can't be written out whole
  # (it refers to itself). Words and numbers are kept, a list is kept as words, anything else by its class.
  def plain(context)
    context.transform_values do |value|
      case value
      when String, Symbol, Numeric, true, false, nil then value
      when Array then value.map(&:to_s)
      else value.class.name
      end
    end
  end
end

Rails.error.subscribe(ErrorLog.new)
