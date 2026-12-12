module Coach
  # A student's finished lessons on their page (docs/superpowers/specs/2026-12-10-student-page-design.md),
  # newest first, 20 at a time, each with what happened in the words the app shows: "S$76.28 earned",
  # "Taught", "S$76.28 late cancel", "Rained off", "Cancelled by Lisa", "Cancelled by you",
  # "Cancelled, account switched off", "Cancelled" or "Declined". A lesson's money is its CoachEarnings after HiCoach's fee, a chargeback
  # taking its amount off.
  class StudentHistory
    PER_PAGE = 20

    def initialize(coach_profile, learner_id, page: 1)
      @coach = coach_profile
      @learner_id = learner_id
      @page = [ page.to_i, 1 ].max
    end

    def call
      # One lesson more than a page, to know whether there is a next page.
      found = Lesson.where(coach_profile: @coach, learner_id: @learner_id, status: %w[completed cancelled declined])
                    .includes(:payer, cancellation: :cancelled_by)
                    .order(starts_at: :desc, id: :desc).offset((@page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
      lessons = found.first(PER_PAGE)
      @earned = CoachEarning.where(lesson_id: lessons.map(&:id)).group(:lesson_id).sum(:amount_cents)
      { lessons: lessons.map { row(_1) }, next_page: (@page + 1 if found.size > PER_PAGE) }
    end

    private

    def row(lesson)
      { id: lesson.id, starts_at: LessonCard.iso(lesson.starts_at), ends_at: LessonCard.iso(lesson.ends_at),
        location_name: lesson.location_name, outcome: outcome(lesson) }
    end

    def outcome(lesson)
      earned = @earned.fetch(lesson.id, 0)
      case lesson.status
      when "declined" then "Declined"
      when "completed" then earned.positive? ? "#{Copy.money(earned)} earned" : "Taught"
      else cancelled(lesson, earned)
      end
    end

    # A late cancellation the coach was paid for keeps saying so even after a waiver: the coach keeps
    # the money (Cancellation#charged?).
    def cancelled(lesson, earned)
      cancellation = lesson.cancellation
      return "Cancelled" unless cancellation
      return "#{Copy.money(earned)} late cancel" if cancellation.late? && earned.positive?

      case cancellation.reason
      when "weather" then "Rained off"
      when "student", "student_holiday" then "Cancelled by #{Copy.first_name(asked_by(cancellation, lesson)&.name)}"
      when "coach", "coach_holiday" then "Cancelled by you"
      when "link_declined" then "Declined"
      when SwitchedOff::REASON then "Cancelled, account switched off"
      else "Cancelled"
      end
    end

    # Who asked for a student's cancellation: whoever cancelled, unless that was the coach doing it
    # for them ("Student asked", or a student holiday the coach set), when it is the payer.
    def asked_by(cancellation, lesson)
      by = cancellation.cancelled_by
      by.nil? || by.id == @coach.user_id ? lesson.payer : by
    end
  end
end
