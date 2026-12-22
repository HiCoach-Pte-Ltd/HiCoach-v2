module Coach
  # The weeks of a coach's active weekly lessons in a range of times, split into the ones still to come
  # whose lessons aren't made yet (lessons are made 4 weeks ahead) and the ones a student's holiday
  # takes out. Weeks in the coach's own holidays are in neither. A week counts as paid by card, at its
  # weekly rate.
  class WeeksAhead
    # cents: what the week would pay the coach, after HiCoach's fee. recorded: the week is already kept
    # as a cancelled lesson or a skipped week, so LostLessons counts it too.
    Week = Data.define(:learner, :starts_at, :cents, :recorded)

    def initialize(coach_profile, range:)
      @coach = coach_profile
      @range = range
    end

    def to_come = weeks[true] || []
    def away = weeks[false] || []

    private

    def weeks
      @weeks ||= begin
        shown = all_series.index_with { Series::Occurrences.new(_1).between(@range.begin, @range.end) }
        made = Series::Occurrences.lessons_for_all(shown)
        shown.flat_map { |series, weeks| weeks_of(series, weeks, made) }.group_by(&:first).transform_values { |list| list.map(&:last) }
      end
    end

    # [[whether it happens, week]]
    def weeks_of(series, weeks, made)
      reasons = series.series_weeks.to_h { [ _1.usual_starts_at, _1.reason ] }
      weeks.filter_map do |one|
        lesson = made[[ series.id, one.usual_starts_at ]]
        happens = happens?(one, lesson, reasons[one.usual_starts_at], series)
        next if happens.nil?

        [ happens, Week.new(learner: series.learner, starts_at: one.starts_at.in_time_zone, cents: cents_of(series, one, lesson),
                            recorded: lesson.present? || one.status == "skipped") ]
      end
    end

    # true for a week to come, false for one the student's holiday takes out, nil for a week that is
    # counted with the lessons booked or doesn't happen.
    def happens?(week, lesson, reason, series)
      return (false if lesson.cancellation&.reason == "student_holiday") if lesson
      return (false if reason == "student_holiday") if week.status == "skipped"

      date = week.starts_at.to_date
      return if covers?(coach_holidays, date)

      !covers?(student_holidays.select { _1.learner_id == series.learner_id }, date)
    end

    def covers?(holidays, date) = holidays.any? { (_1.starts_on.._1.ends_on).cover?(date) }

    def cents_of(series, week, lesson)
      minutes = ((week.ends_at - week.starts_at) / 60).round
      fee = lesson&.fee || Series::Extend.fee_for(week.usual_starts_at)
      fee.coach_receives_cents(::PromoCodes::Price.week_cents(series, week.usual_starts_at, minutes, rate_at: week.starts_at, coach: true) + series.surcharge_cents)
    end

    def all_series
      @all_series ||= RecurringSeries.where(coach_profile: @coach, status: "active").includes(:learner, :series_periods, :series_weeks).to_a
    end

    def coach_holidays = @coach_holidays ||= CoachHoliday.where(coach_profile: @coach).to_a

    # Holidays the students set, or this coach set for them.
    def student_holidays
      @student_holidays ||= StudentHoliday.where(learner_id: all_series.map(&:learner_id), coach_profile_id: [ nil, @coach.id ])
                                          .where("ends_on >= ?", @range.begin.to_date).to_a
    end
  end
end
