# Every 15 minutes: one email to staff when somebody was reported since the last one (ReportAlert).
class ReportAlertJob < ApplicationJob
  queue_as :default

  def perform = ReportAlert.send_for(Time.current)
end
