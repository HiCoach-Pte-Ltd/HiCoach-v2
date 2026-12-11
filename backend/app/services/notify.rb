# Records a notification for a person. Push is a later slice; until then every notification is
# in-app, and the few a student loses a lesson without are also emailed (Emails::Urgent). A price
# change emails its own, one for all its notices (Emails::PriceChange).
module Notify
  def self.record(user:, kind:, lesson: nil, series: nil, holiday: nil, data: {})
    notification = Notification.create!(user: user, kind: kind, lesson: lesson, recurring_series: series, coach_holiday: holiday,
                                        data: data)
    Emails::Urgent.send_for(notification)
    notification
  end
end
