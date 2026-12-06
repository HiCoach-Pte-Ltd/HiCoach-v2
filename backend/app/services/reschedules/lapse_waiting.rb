module Reschedules
  # When a lesson is cancelled (a skipped week, a coach cancellation), any reschedule request still
  # waiting on it lapses: there is nothing left to move. Nobody is told here; the cancellation itself
  # tells the payer. Runs inside the caller's CoachLock.
  module LapseWaiting
    # Returns how many requests lapsed.
    def self.for_lesson(lesson, now:)
      lesson.reschedule_requests.where(status: "waiting").update_all(status: "lapsed", updated_at: now)
    end
  end
end
