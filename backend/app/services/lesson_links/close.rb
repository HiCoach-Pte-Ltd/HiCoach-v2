module LessonLinks
  # Closes a lesson link nobody has confirmed (spec, "Payment links" and "Lesson links and Invite:
  # answers of 7 Dec 2026"). A series link closes whole: the series is cancelled with every lesson it has
  # waiting for the student. Each lesson is cancelled with a Cancellation for the kind:
  #   link_withdrawn          the coach took it back (Lessons::CancelByCoach, or a holiday over it)
  #   another_booking_accepted another booking took its time; the link page then says so (closed_reason
  #                           taken) and shows the coach's booking page
  #   no_answer_from_student  the lesson ended before anyone confirmed it
  #   link_declined           the student declined it (Decline); the link page then says so
  # Nothing is charged and no penalty point is given: nothing was agreed. Tells no one, except a chat that shows
  # the lesson as a card and is open (Chat::Live), and whoever's card was charged early for it (MoneyBack); callers do.
  # Call it inside CoachLock.with.
  module Close
    KINDS = %w[link_withdrawn another_booking_accepted no_answer_from_student link_declined].freeze

    # lesson: any lesson of the link. by: the coach, when they took it back, or the student who
    # declined it. told: whoever reads of this lesson from the caller. Returns the lessons closed, soonest first.
    def self.call(lesson, kind:, now:, by: nil, told: nil)
      raise ArgumentError, "unknown kind #{kind}" unless KINDS.include?(kind)

      series = lesson.recurring_series if lesson.recurring_series&.status == "waiting_for_student"
      lessons = series ? series.lessons.where(status: "waiting_for_student").order(:starts_at).to_a : [ lesson ]
      paid = MoneyBack.waiting(lessons)
      lessons.each { cancel(_1, kind, now, by) }
      MoneyBack.tell(paid.reject { _1.payer_id == by&.id || (_1.payer_id == told&.id && _1.lesson_id == lesson.id) })
      series&.update!(status: "cancelled")
      link = series ? series.lesson_link : lesson.lesson_link
      link&.update!(closed_reason: "taken") if kind == "another_booking_accepted"
      Chat::Live.card(link) if link && series # One lesson's own card is told by its Cancellation.
      lessons
    end

    def self.cancel(lesson, kind, now, by)
      decision = Cancellations::Rules.decide(lesson: lesson, kind: kind, now: now)
      Cancellation.create!(lesson: lesson, reason: decision.reason, inside_window: decision.inside_window, cancelled_at: now,
                           cancelled_by: by)
      lesson.update!(status: "cancelled")
    end
    private_class_method :cancel
  end
end
