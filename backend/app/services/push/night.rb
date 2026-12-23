module Push
  # A push that a stop of the jobs made late wakes nobody: between 10 pm and 8 am it waits until 8 am (Recommended:
  # Claude's choice, 23 Dec 2026; docs/deploy/bad-days.md, "The jobs stop"). It goes at once when it names anything in the
  # next 12 hours, a lesson or a time to answer by, and when it would expire before 8 am (Push::Message, expires_at), so
  # waiting never loses one. The night is the reminders' (Reminders::Schedule).
  #
  # Only notices and chat messages: a page queues those while nothing sends them. A reminder is queued by a job, which
  # looks at the night itself.
  module Night
    # Longer than Firebase's four tries, and as long as a job may wait before the jobs count as stopped.
    LATE = JobsHealth::WAIT
    SOON = 12.hours
    # A time or a day as a notice keeps it (Notification#data), wherever in it.
    MOMENTS = /"(\d{4}-\d\d-\d\d(?:T[^"]+)?)"/

    # Puts the push's job off until 8 am, and says so. The block says whether it can't wait, from the next 12 hours and that
    # 8 am: it is asked only for a late push at night.
    def self.put_off?(job, now: Time.current)
      morning = Reminders::Schedule.morning(now)
      return false unless morning && late?(job, now) && !yield(now..(now + SOON), morning)

      job.retry_job(wait_until: morning)
      true
    end

    # It waited itself, or it tells of something the jobs only did now that they are back.
    def self.late?(job, now)
      due_at = job.scheduled_at || job.enqueued_at
      (due_at && due_at < now - LATE) || JobsHealth.just_back?(now: now)
    end

    # Whether a notice names a moment in soon: its lesson as it is now, or any time or day it was recorded with.
    def self.names?(notification, soon)
      return true if notification.lesson && soon.cover?(notification.lesson.starts_at)

      notification.data.to_json.scan(MOMENTS).flatten.any? do |moment|
        moment.include?("T") ? soon.cover?(Time.zone.parse(moment)) : (soon.begin.to_date..soon.end.to_date).cover?(Date.iso8601(moment))
      end
    end

    # Whether the two in a chat have a lesson or a class in soon: the message may be about it.
    def self.meet?(conversation, soon)
      with = { coach_profile_id: conversation.coach_profile_id, starts_at: soon }
      Lesson.exists?(**with, status: "confirmed", payer_id: conversation.person_id) ||
        GroupClassPlace.confirmed.where(payer_id: conversation.person_id).joins(:group_class).exists?(group_classes: with)
    end

    # Whether a push has stopped being useful by then.
    def self.expired_by?(message, morning) = !message.nil? && message.expires_at <= morning
    private_class_method :late?
  end
end
