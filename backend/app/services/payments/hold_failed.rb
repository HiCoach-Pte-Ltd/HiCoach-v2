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
  class HoldFailed
    SERIES_LIMIT = 3

    # Whether the lesson was cancelled because its payer had no card saved, as the two were told (tell). False once
    # those notices are deleted; the pages then say only that the payment couldn't be held.
    def self.no_card?(lesson)
      told = Notification.where(lesson: lesson, kind: "lesson_hold_failed").order(:created_at).last
      told.present? && told.data["no_card"] == true && !told.data["card_failed"]
    end

    def initialize(lesson, now:, by: nil)
      @lesson = lesson
      @by = by
      @now = now
      @coach = lesson.coach_profile
    end

    # The lessons cancelled: none when the lesson was no longer confirmed.
    def call
      CoachLock.with(@coach) do
        @lesson.reload
        next [] unless @lesson.status == "confirmed"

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
                           cancelled_at: @now, cancelled_by: @by)
      lesson.update!(status: "cancelled")
      Reschedules::LapseWaiting.for_lesson(lesson, now: @now)
    end

    def series = @lesson.recurring_series

    def series_over?
      return false unless series&.status == "active"

      Cancellation.joins(:lesson).where(reason: "failed_hold", lessons: { recurring_series_id: series.id }).count >= SERIES_LIMIT
    end

    # The series holds no more time and creates no more weeks; its open lessons still to come go too.
    def end_series
      series.update!(status: "cancelled")
      later = Lesson.where(recurring_series_id: series.id, status: Lessons::CancelByCoach::CANCELLABLE_STATUSES)
                    .where("starts_at > ?", @now).order(:starts_at).to_a
      later.each { cancel(_1, "series_cancelled") }
      later
    end

    def tell(series_ended)
      data = { starts_at: @lesson.starts_at.in_time_zone.iso8601, ends_at: @lesson.ends_at.in_time_zone.iso8601,
               learner_name: @lesson.learner.name, payer_name: @lesson.payer&.name, series_ended: series_ended,
               card_failed: @lesson.card_payments.order(:created_at).last&.status == "failed",
               no_card: @lesson.payer.present? && @lesson.payer.payment_cards.active.none? }
      [ @lesson.payer, (@coach.user unless @by) ].compact.each do |user|
        Notify.record(user: user, kind: "lesson_hold_failed", lesson: @lesson, series: series, data: data)
      end
    end
  end
end
