# Records a notification for a person. Each is in-app; the kinds Push::Words has words for also go to
# the person's phones (Push.send_for), and the few a student loses a lesson without are also emailed
# (Emails::Urgent), as is a lesson or class the coach cancelled (Emails::Cancelled) or a lesson that moves (Emails::Moved), unless the push reached one
# of their phones. A price change emails its own, one for
# all its notices (Emails::PriceChange).
module Notify
  def self.record(user:, kind:, lesson: nil, series: nil, holiday: nil, data: {})
    notification = Notification.new(user: user, kind: kind, lesson: lesson, recurring_series: series, coach_holiday: holiday,
                                    data: data)
    # Fixed now, while the lesson, series, class or holiday it is about is still there: the list of
    # notices reads it later, when that may be gone.
    notification.side = side_of(notification)
    notification.save!
    # Before the push is queued, so the phone and the list of notices say the same.
    ActiveRecord.after_all_transactions_commit { keep_words(notification) }
    Emails::Urgent.send_for(notification)
    Emails::Cancelled.send_for(notification)
    Push.send_for(notification)
    notification
  end

  # The same about a Lesson, or about a student's place in a group class (GroupClassPlace).
  def self.about(subject, user:, kind:, data: {})
    return record(user: user, kind: kind, lesson: subject, data: data) if subject.is_a?(Lesson)

    record(user: user, kind: kind, data: GroupClasses.place_data(subject).merge(data))
  end

  # Working out the side must never stop the notice, or the cancellation or charge it is recorded in,
  # from going through: on an error the side is left empty and worked out when the list is read.
  def self.side_of(notification)
    Push::Words.new(notification).side
  rescue StandardError => e
    Rails.error.report(e, handled: true, context: { kind: notification.kind })
    nil
  end

  # A notice says what was true when it was sent: its words are written once the change it tells of is
  # saved for good (the lesson moved, the request made) and kept, so a later change to the lesson,
  # class or price doesn't reword it. Words that fail, or a notice whose subject is already gone, keep
  # nothing: it is then worded when read, as older rows are.
  def self.keep_words(notification)
    message = Push::Words.new(notification).message or return
    notification.update_columns(title: message.title, body: message.body)
  rescue StandardError => e
    Rails.error.report(e, handled: true, context: { notification_id: notification.id, kind: notification.kind })
  end
  private_class_method :side_of, :keep_words
end
