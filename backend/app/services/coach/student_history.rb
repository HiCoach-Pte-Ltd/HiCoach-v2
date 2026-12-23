module Coach
  # A student's finished lessons and group classes on their page (docs/superpowers/specs/2026-12-10-student-page-design.md),
  # newest first, 20 at a time, each with what happened in the words the app shows: "S$76.28 earned",
  # "Taught", "S$76.28 late cancel", "Rained off", "Cancelled by Lisa", "Cancelled by you",
  # "Cancelled by HiCoach", "Cancelled", "Class cancelled" or "Declined". A lesson's money is its CoachEarnings after HiCoach's
  # fee, a chargeback taking its amount off. A class's row has group_class_id, to open it with.
  class StudentHistory
    PER_PAGE = 20

    def initialize(coach_profile, learner_id, page: 1, now: Time.current)
      @coach = coach_profile
      @learner_id = learner_id
      @page = [ page.to_i, 1 ].max
      @now = now
    end

    def call
      # One more than a page, to know whether there is a next page.
      found = newest.drop((@page - 1) * PER_PAGE).first(PER_PAGE + 1)
      ids = found.first(PER_PAGE).map(&:last)
      lessons = Lesson.where(id: ids).includes(:payer, cancellation: :cancelled_by).index_by(&:id)
      places = GroupClassPlace.where(id: ids).includes(:payer, :no_show_report, group_class: :sport).index_by(&:id)
      @earned = %i[lesson_id group_class_place_id].map { |key| CoachEarning.where(key => ids).group(key).sum(:amount_cents) }.reduce(:merge)
      { lessons: ids.map { lessons[_1] ? row(lessons[_1]) : class_row(places.fetch(_1)) }, next_page: (@page + 1 if found.size > PER_PAGE) }
    end

    private

    # [start, id] of every finished lesson and class place, the newest first.
    def newest
      lessons = Lesson.where(coach_profile: @coach, learner_id: @learner_id, status: %w[completed cancelled declined])
      (lessons.pluck(:starts_at, :id) + class_places).sort.reverse
    end

    # The places in classes that are over or cancelled, and those given up. One for each class: a child can have a row
    # with each parent, and the one they came with, else the one paid for, else the latest given up, is what happened.
    def class_places
      GroupClassPlace.joins(:group_class).where(learner_id: @learner_id, group_classes: { coach_profile_id: @coach.id })
                     .where("(group_class_places.status = 'confirmed' AND (group_classes.status = 'cancelled' OR group_classes.ends_at <= ?)) " \
                            "OR (group_class_places.status = 'cancelled' AND group_class_places.cancelled_at IS NOT NULL)", @now)
                     .order(Arel.sql("group_class_places.status = 'confirmed' DESC, group_class_places.late_charge_cents IS NOT NULL DESC, " \
                                     "group_class_places.cancelled_at DESC"))
                     .pluck(:group_class_id, "group_classes.starts_at", :id).uniq(&:first).map { _1.drop(1) }
    end

    def row(lesson)
      { id: lesson.id, group_class_id: nil, class_title: nil, starts_at: LessonCard.iso(lesson.starts_at), ends_at: LessonCard.iso(lesson.ends_at),
        location_name: lesson.location_name, outcome: outcome(lesson) }
    end

    def class_row(place)
      group_class = place.group_class
      { id: place.id, group_class_id: group_class.id, class_title: group_class.shown_title, starts_at: LessonCard.iso(group_class.starts_at),
        ends_at: LessonCard.iso(group_class.ends_at), location_name: group_class.location_name, outcome: class_outcome(place) }
    end

    def class_outcome(place)
      earned = @earned.fetch(place.id, 0)
      if place.status == "cancelled"
        return "#{Copy.money(earned)} late cancel" if place.late? && earned.positive?

        return place.cancelled_reason ? "Cancelled" : "Cancelled by #{Copy.first_name(place.payer.name)}"
      end
      return "Class cancelled" if place.group_class.status == "cancelled"
      return "Cancelled" if place.missed_by_coach?

      earned.positive? ? "#{Copy.money(earned)} earned" : "Taught"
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
      when SwitchedOff::REASON then SwitchedOff::SHORT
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
