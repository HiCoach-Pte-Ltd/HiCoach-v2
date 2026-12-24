# Every 15 minutes: one email to staff when somebody was reported since the last one (ReportAlert), and one when a
# bank's dispute got a day to answer by (StaffWork).
class ReportAlertJob < ApplicationJob
  queue_as :default

  def perform
    ReportAlert.send_for(Time.current)
    StaffWork.tell_new
  end
end
