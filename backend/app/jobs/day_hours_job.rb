# Every night at 3:32 am, once lessons that ran past midnight have ended: each coach's day that ended
# is saved as it was, then busy times that ended over a day ago are deleted (Coach::DayHours).
class DayHoursJob < ApplicationJob
  queue_as :default

  def perform
    Disposal.record!({ calendar_busy_times: Coach::DayHours.sweep(now: Time.current) }, at: Time.current)
  end
end
