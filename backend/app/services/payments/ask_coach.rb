module Payments
  # A lesson lost its hold after its deadline and can't be held again (LostHold.payment_for): the
  # coach is asked whether to teach it, and the payer to fix the payment (spec, "A hold lost close
  # to the lesson", Joshua, 11 Dec 2026). Both are told once for each hold lost (lesson_hold_lost).
  # So they are when Airwallex still can't be reached 12 hours before the lesson (PlaceHold.last_try); lost is then the
  # payment that was never held.
  class AskCoach
    def initialize(lesson, lost)
      @lesson = lesson
      @lost = lost
    end

    # The LostHold. The lesson is locked while it is looked up, so that two runs of CardHoldsJob at once ask once.
    def call
      @lesson.with_lock("FOR NO KEY UPDATE") do
        record = @lesson.lost_hold || @lesson.build_lost_hold
        next record if record.card_payment_id == @lost.id

        record.update!(card_payment: @lost, status: "waiting", answered_at: nil, answered_by: nil)
        tell
        record
      end
    end

    private

    def tell
      data = { starts_at: @lesson.starts_at.in_time_zone.iso8601, ends_at: @lesson.ends_at.in_time_zone.iso8601,
               amount_cents: Lessons::Payment.new(@lesson, now: Time.current).card_cents,
               coach_name: @lesson.coach_profile.user.name, learner_name: @lesson.learner.name, out_of_reach: @lesson.lost_hold.out_of_reach? }
      [ @lesson.payer, @lesson.coach_profile.user ].each do |user|
        Notify.record(user: user, kind: "lesson_hold_lost", lesson: @lesson, data: data)
      end
    end
  end
end
