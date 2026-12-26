module Coach
  # A student's finished lessons and group classes on their page (docs/superpowers/specs/2026-12-10-student-page-design.md),
  # newest first, 20 at a time, each with what happened in the words the app shows: "S$76.28 earned",
  # "Taught", "S$76.28 late cancel", "Cancelled for weather", "Cancelled by Lisa", "Cancelled by you",
  # "Cancelled by HiCoach", "You didn't show up", "Lisa's payment couldn't be held", "You skipped this week", what ended a
  # booking nobody had agreed to (LessonDetailLines::NEVER_AGREED) or "Declined". A lesson's money is its CoachEarnings after HiCoach's fee, a chargeback
  # taking its amount off. A group class has its name (class_title) and the same words for the student's own place,
  # with "Too few students" for what only a class can say.
  class StudentHistory
    PER_PAGE = 20

    def initialize(coach_profile, learner_id, page: 1, now: Time.current)
      @coach = coach_profile
      @now = now
      @learner_id = learner_id
      @page = [ page.to_i, 1 ].max
    end

    def call
      # One more than a page, to know whether there is a next page.
      found = latest(@page * PER_PAGE + 1).drop((@page - 1) * PER_PAGE)
      { lessons: rows(found.first(PER_PAGE).map(&:last)), next_page: (@page + 1 if found.size > PER_PAGE) }
    end

    private

    # [ start, id ] of the latest so many lessons and places in classes together, the latest first.
    def latest(count)
      lessons = Lesson.where(coach_profile: @coach, learner_id: @learner_id, status: %w[completed cancelled declined])
                      .order(starts_at: :desc, id: :desc).limit(count).pluck(:starts_at, :id)
      places = StudentClasses.past(@coach, @learner_id, @now)
                             .order("group_classes.starts_at DESC", id: :desc).limit(count).pluck("group_classes.starts_at", :id)
      (lessons + places).sort.reverse.first(count)
    end

    def rows(ids)
      lessons = Lesson.where(id: ids).includes(:payer, cancellation: :cancelled_by).index_by(&:id)
      places = GroupClassPlace.where(id: ids).includes(:payer, group_class: %i[started_by accepted_no_shows]).index_by(&:id)
      @earned = CoachEarning.where(lesson_id: ids).group(:lesson_id).sum(:amount_cents)
                            .merge(CoachEarning.where(group_class_place_id: ids).group(:group_class_place_id).sum(:amount_cents))
      ids.map { |id| lessons[id] ? row(lessons[id], outcome(lessons[id])) : class_row(places.fetch(id)) }
    end

    # class_title: a group class's name, whose id it then is; nil for a lesson.
    def row(lesson, outcome, class_title = nil)
      { id: lesson.id, starts_at: LessonCard.iso(lesson.starts_at), ends_at: LessonCard.iso(lesson.ends_at),
        location_name: lesson.location_name, class_title: class_title, outcome: outcome }
    end

    def class_row(place) = row(place.group_class, place_outcome(place), place.group_class.shown_title)

    def place_outcome(place)
      earned = @earned.fetch(place.id, 0)
      return class_cancelled(place.group_class) if place.group_class.status == "cancelled"
      return "You didn't show up" if place.missed_by_coach? && place.group_class.coach_absent?
      return earned.positive? ? "#{Copy.money(earned)} earned" : "Taught" unless place.late?

      earned.positive? ? "#{Copy.money(earned)} late cancel" : "Cancelled by #{Copy.first_name(place.payer.name)}"
    end

    def class_cancelled(group_class)
      case group_class.cancelled_reason
      when "weather" then "Cancelled for weather"
      when "coach", "holiday" then "Cancelled by you"
      when "too_few" then "Too few students"
      when "starter" then "Cancelled by #{Copy.first_name(group_class.started_by&.name)}"
      when SwitchedOff::REASON then SwitchedOff::SHORT
      else "Cancelled"
      end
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
      when "weather" then "Cancelled for weather"
      when "student", "student_holiday" then "Cancelled by #{Copy.first_name(asked_by(cancellation, lesson)&.name)}"
      when "coach", "coach_holiday" then "Cancelled by you"
      when "coach_no_show" then "You didn't show up"
      when "failed_hold", "series_cancelled"
        if cancellation.approval_shut? then "Payment couldn't be approved while HiCoach was closed"
        elsif cancellation.not_approved? then "Payment not approved in time"
        elsif cancellation.out_of_reach? then "HiCoach couldn't reach the bank"
        else "#{Copy.first_name(lesson.payer.name)}'s payment couldn't be held"
        end
      when "week_skipped" then cancellation.cancelled_by_id == @coach.user_id ? "You skipped this week" : "This week was skipped"
      when *LessonDetailLines::NEVER_AGREED.keys then LessonDetailLines::NEVER_AGREED[cancellation.reason]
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
