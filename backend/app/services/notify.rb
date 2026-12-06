# Records a notification for a person. Delivery (push, email) is a later slice; until then every
# notification is in-app and unsent.
module Notify
  def self.record(user:, kind:, lesson: nil, series: nil, holiday: nil, data: {})
    Notification.create!(user: user, kind: kind, lesson: lesson, recurring_series: series, coach_holiday: holiday, data: data)
  end
end
