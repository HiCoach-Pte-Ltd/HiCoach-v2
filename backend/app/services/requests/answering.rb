module Requests
  # The refusals every answer to a request shares: not waiting any more, or too late.
  module Answering
    # A booking is the coach's to answer while it waits for the coach and does not belong to a
    # series request (that is the series' to answer), until its answer deadline.
    def self.refuse_unless_waiting_booking!(coach_profile, lesson, now)
      refuse("not_waiting") unless Coach::Requests.waiting_bookings(coach_profile).exists?(id: lesson.id)
      refuse_if_late!(lesson.answer_by, now)
    end

    # Answering at or after the deadline is refused; the timer lapses the request then.
    def self.refuse_if_late!(answer_by, now)
      refuse("too_late") if now >= answer_by
    end

    def self.refuse(code)
      raise Refused.new(code, Copy.refusal(code))
    end
  end
end
