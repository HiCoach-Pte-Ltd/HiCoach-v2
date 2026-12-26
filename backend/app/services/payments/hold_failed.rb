module Payments
  # A lesson's card hold failed: the card was declined, or the money still wasn't held when it had to
  # be (PlaceHold.deadline). Spec, "Charging and credits", 5, and "Recurring lessons": "If a lesson's
  # card hold fails, that lesson is cancelled. After 3 failed holds the series is cancelled".
  #
  # The lesson is cancelled with the reason failed_hold: nothing is charged and the coach gets no
  # penalty point. The third failed hold of a series (counted over the whole series; Recommended)
  # ends it: its later lessons that are still open are cancelled as series_cancelled, and it
  # holds no more time. The payer and the coach are each told (lesson_hold_failed).
  #
  # by: the coach's login, when the coach called off a lesson whose hold was lost close to it
  # (AnswerLostHold); the coach isn't told of that. Nil when HiCoach cancels it.
  # out_of_reach: Airwallex couldn't be reached to hold the money (OutOfReach). It is kept with each cancellation
  # (Cancellation::OUT_OF_REACH), so nobody is told it was the card, and it never counts as one of the 3 that end a series.
  # Nor does one the coach calls off when Airwallex answered only after that, and the bank wants an approval (LostHold).
  # Kept the same way: the payer hadn't approved the payment with their bank in time (NOT_APPROVED), unless unsure:
  # Airwallex couldn't say whether they had. Both then read that HiCoach is still checking the payment, not that nothing
  # was charged. When staff had stopped the cards at the end of their time, nobody could approve it (APPROVAL_SHUT):
  # that is said instead, and the rest is as for a payment not approved.
  class HoldFailed
    SERIES_LIMIT = 3

    # Whether a lesson this cancelled had no card to try. A hold that was tried left a CardPayment, whatever became of it.
    def self.no_card?(lesson) = lesson.card_payments.none?

    def initialize(lesson, now:, by: nil, out_of_reach: false, unsure: false)
      @lesson = lesson
      @by = by
      @out_of_reach = out_of_reach
      @unsure = unsure
      @now = now
      @coach = lesson.coach_profile
    end

    # The lessons cancelled: none when the lesson was no longer confirmed, or its bank approved the payment in the same
    # moment, so that its money is held after all.
    def call
      CoachLock.with(@coach) do
        @lesson.reload
        next [] unless @lesson.status == "confirmed"
        next [] if @by.nil? && @lesson.card_payments.exists?(status: "held")

        known = !@by && !@out_of_reach && !@unsure
        @approval_shut = known && PlaceHold.approval_shut?(@lesson, @lesson)
        @not_approved = known && (@approval_shut || CardPayment.waited_for_approval?(@lesson, now: @now))
        cancel(@lesson, "failed_hold")
        ended = series_over?
        later = ended ? end_series : []
        tell(ended)
        [ @lesson, *later ]
      end
    end

    private

    def cancel(lesson, reason)
      Cancellation.create!(lesson: lesson, reason: reason, inside_window: @now > lesson.cancellation_window_closes_at,
                           cancelled_at: @now, cancelled_by: @by, detail: detail)
      lesson.update!(status: "cancelled")
      Reschedules::LapseWaiting.for_lesson(lesson, now: @now)
    end

    def detail
      if @out_of_reach then Cancellation::OUT_OF_REACH
      elsif @approval_shut then Cancellation::APPROVAL_SHUT
      elsif @not_approved then Cancellation::NOT_APPROVED
      end
    end

    def series = @lesson.recurring_series

    def series_over?
      return false unless series&.status == "active"

      Cancellation.joins(:lesson).where(reason: "failed_hold", detail: [ nil, *Cancellation::UNAPPROVED ], lessons: { recurring_series_id: series.id })
                  .where.not(lesson_id: LostHold.called_off_unreached.select(:lesson_id)).count >= SERIES_LIMIT
    end

    # The series holds no more time and creates no more weeks; its open lessons still to come go too.
    def end_series
      series.update!(status: "cancelled")
      later = Lesson.where(recurring_series_id: series.id, status: Lessons::CancelByCoach::CANCELLABLE_STATUSES)
                    .where("starts_at > ?", @now).order(:starts_at).to_a
      later.each { cancel(_1, "series_cancelled") }
      later
    end

    # Whether later weeks of the weekly lesson stay booked for the same payer: "card" when the card pays for any of them,
    # "credit" when none needs it, nil when there are none. Kept with the notice, as the email is written later.
    def other_weeks
      return unless series&.status == "active"

      later = series.lessons.where(status: "confirmed", payer_id: @lesson.payer_id).where("starts_at > ?", @lesson.starts_at).to_a
      return if later.empty?

      later.any? { Lessons::Payment.new(_1, now: @now).card_cents.positive? } ? "card" : "credit"
    end

    def tell(series_ended)
      data = { starts_at: @lesson.starts_at.in_time_zone.iso8601, ends_at: @lesson.ends_at.in_time_zone.iso8601,
               learner_name: @lesson.learner.name, payer_name: @lesson.payer&.name, series_ended: series_ended,
               card_failed: @lesson.card_payments.order(:created_at).last&.status == "failed",
               no_card: @lesson.payer.present? && @lesson.payer.payment_cards.active.none?, out_of_reach: @out_of_reach,
               not_approved: @not_approved, approval_shut: @approval_shut, checking: @unsure, other_weeks: other_weeks }
      [ @lesson.payer, (@coach.user unless @by) ].compact.each do |user|
        Notify.record(user: user, kind: "lesson_hold_failed", lesson: @lesson, series: series, data: data)
      end
      OtherParents.tell_of("cancelled", @lesson, weekly: series_ended || nil)
    end
  end
end
