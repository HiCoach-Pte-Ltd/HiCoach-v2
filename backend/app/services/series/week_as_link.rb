module Series
  # A week of a weekly lesson the coach booked as confirmed (Lessons::BookConfirmed) that the credit
  # doesn't cover, when the one who pays has no saved card (spec, "Lessons the coach confirms: weekly
  # lessons too", Decided, Joshua, 11 Dec 2026): that week is sent to them as a lesson link to accept
  # and pay (lesson_link_sent), and the coach is told (week_sent_as_link).
  #
  # CardHoldsJob calls it when the week's hold is due, 6 days before it: by then a package that
  # renews has renewed, and a card saved since is held as for any weekly lesson. The week's lesson
  # waits for the student as any lesson link does: it shows under "Waiting for you" with the link's
  # reminders (Reminders::Waiting), holds no time, needs a card to accept (LessonLinks::Confirm) and
  # closes at the lesson's end (LessonLinks::Expire). Credit it had reserved for part of it stays
  # reserved until it is accepted or closes (Credits::Settle). The weekly lesson goes on.
  #
  # Not a week whose hold was placed and then lost close to the lesson: there the coach chooses
  # whether to teach it (Payments::AskCoach), as for any lesson. A week sent before, accepted and
  # then left with no hold and no card goes out again through the link it had.
  class WeekAsLink
    # Whether the lesson is such a week, for a payer with no saved card to hold.
    def self.for?(lesson)
      lesson.recurring_series&.coach_confirmed_at.present? && Payments::PlaceHold.card_for(lesson.payer).nil? &&
        LostHold.payment_for(lesson).nil?
    end

    def initialize(lesson, now:)
      @lesson = lesson
      @now = now
      @coach = lesson.coach_profile
    end

    # The link made, or nil when the week no longer needs one.
    def call
      CoachLock.with(@coach) do
        @lesson.reload
        next unless @lesson.status == "confirmed" && self.class.for?(@lesson) && Payments::PlaceHold.due?(@lesson, @now)

        @lesson.update!(status: "waiting_for_student")
        Reschedules::LapseWaiting.for_lesson(@lesson, now: @now)
        link = @lesson.lesson_link || LessonLink.create!(coach_profile: @coach, lesson: @lesson, place_chosen_by: "coach",
                                                         for_child: @lesson.learner.user_id != @lesson.payer_id)
        Notify.record(user: @coach.user, kind: "week_sent_as_link", lesson: @lesson, series: @lesson.recurring_series,
                      data: { starts_at: @lesson.starts_at.in_time_zone.iso8601, ends_at: @lesson.ends_at.in_time_zone.iso8601,
                              learner_name: @lesson.learner.name, payer_name: @lesson.payer.name })
        LessonLinks::Create.tell(link)
        link
      end
    end
  end
end
