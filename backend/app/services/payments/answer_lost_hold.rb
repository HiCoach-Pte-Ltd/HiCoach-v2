module Payments
  # The coach chooses what happens to a lesson whose hold was lost close to it (spec, "A hold lost
  # close to the lesson", Joshua, 11 Dec 2026).
  #
  # Teach it: the lesson stays, and the card is tried again at its end (CardChargesJob).
  # Call it off: the lesson is cancelled as a failed hold (HoldFailed): nothing is charged, the coach
  # gets no penalty point, and it counts towards the 3 that end a series, unless it is only that Airwallex can't be reached.
  # No answer by the start: the lesson stays on, as if the coach had chosen to teach it.
  #
  # Refused (Requests::Refused): not_waiting (answered already, held again, or started).
  class AnswerLostHold
    def initialize(lesson, teach:, by:, now:)
      @lesson = lesson
      @teach = teach
      @by = by
      @now = now
    end

    # The LostHold.
    def call
      CoachLock.with(@lesson.coach_profile) do
        record = LostHold.answerable.find_by(lesson_id: @lesson.id)
        raise ::Requests::Refused.new("not_waiting", Copy.refusal("lost_hold_answered")) unless record

        out_of_reach = record.out_of_reach?
        record.update!(status: @teach ? "teaching" : "called_off", answered_at: @now, answered_by: @by)
        # The payer may have approved a payment since, which HiCoach hasn't heard of.
        HoldFailed.new(@lesson, now: @now, by: @by, out_of_reach: out_of_reach, unsure: CardPayment.still_checking?(@lesson.reload)).call unless @teach
        record
      end
    end
  end
end
