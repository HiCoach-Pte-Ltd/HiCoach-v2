module Requests
  # The hold at booking (spec, "Charging and credits", 4): while payments are on, each lesson asked
  # for that starts within 6 days has its price held on the card before the coach is told. A
  # declined card books nothing: every lesson of the request is removed, and any hold already placed
  # for it is let go (card_declined). Book and SkippedWeeks::Ask use it, outside the coach's lock
  # (Airwallex can take seconds).
  module BookingHolds
    # Holds each lesson that is due (Payments::PlaceHold). Returns the first lesson whose hold the
    # bank wants to approve with the person, or nil. A declined card, no card to hold, or Airwallex
    # out of reach removes the whole request and refuses (card_needed, card_declined,
    # card_hold_unavailable).
    def self.place!(lessons, coach:, now:)
      waiting = nil
      lessons.each do |lesson|
        next unless Payments::PlaceHold.due?(lesson, now)

        payment = Payments::PlaceHold.new(lesson, now: now).call
        code = "card_needed" if payment.nil?
        code = "card_declined" if payment&.status == "failed"
        if code
          undo(lessons, coach: coach, now: now)
          raise Refused.new(code, Copy.refusal("book_#{code}"))
        end
        waiting ||= lesson if payment.status == "needs_action"
      end
      waiting
    rescue Payments::Unavailable
      undo(lessons, coach: coach, now: now)
      raise Refused.new("card_hold_unavailable", Copy.refusal("card_hold_unavailable"))
    end

    # Nothing is booked: holds placed for the request are let go and its lessons removed. A lesson
    # whose hold couldn't be let go just now is cancelled instead (failed_hold), so CardHoldsJob lets
    # it go; one the coach answered in the same moment is left as it is.
    def self.undo(lessons, coach:, now:)
      lessons.each { |lesson| lesson.card_payments.open.each { let_go(_1, now) } }
      CoachLock.with(coach) do
        lessons.each do |lesson|
          lesson.reload
          next unless lesson.status == "waiting_for_coach"
          if lesson.card_payments.open.none?
            lesson.destroy!
            # Credit it had reserved is free again: the payer's other booked lessons take it.
            Credits::TopUp.soon(lesson) if lesson.reserved_credit_minutes.positive?
            next
          end

          Cancellation.create!(lesson: lesson, reason: "failed_hold", inside_window: now > lesson.cancellation_window_closes_at,
                               cancelled_at: now)
          lesson.update!(status: "cancelled")
        end
      end
    end

    def self.let_go(payment, now)
      Payments::ReleaseHold.new(payment, now: now).call
    rescue Payments::Unavailable
      nil
    end
  end
end
