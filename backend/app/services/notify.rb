# Records a notification for a person. Each is in-app; the kinds Push::Words has words for also go to
# the person's phones (Push.send_for), and the few a student loses a lesson without are also emailed
# (Emails::Urgent), unless the push reached one of their phones. A price change emails its own, one for
# all its notices (Emails::PriceChange).
module Notify
  def self.record(user:, kind:, lesson: nil, series: nil, holiday: nil, data: {})
    notification = Notification.new(user: user, kind: kind, lesson: lesson, recurring_series: series, coach_holiday: holiday,
                                    data: data)
    # Fixed now, while the lesson, series, class or holiday it is about is still there: the list of
    # notices reads it later, when that may be gone.
    notification.side = Push::Words.new(notification).side
    notification.save!
    Emails::Urgent.send_for(notification)
    Push.send_for(notification)
    notification
  end
end
