# A problem the code caught and carried on from is reported with `Rails.error.report(e, handled: true)`.
# Nothing listened to those reports, so they reached nobody. This writes each one to the log as one
# line that starts "Error report:", where Cloud Logging keeps it and staff can search for it.
# shortcut: the log is the only place these go, swap or add a subscriber when crash reporting is wired.
class ErrorLog
  LEVELS = { error: :error, warning: :warn, info: :info }.freeze

  # Errors nobody caught are already logged by Rails with their backtrace, so only caught ones are written.
  def report(error, handled:, severity:, context:, source: nil)
    return unless handled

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
