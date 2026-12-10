module Coach
  # Next month's forecast on the "Earnings" screen: what lessons already booked, and weekly lessons
  # whose weeks aren't made yet, would pay after HiCoach's fee, less the ones students' holidays take
  # out. Weeks in the coach's own holidays aren't counted at all. A week not made yet counts as paid
  # by card, at its weekly rate. Requests waiting for an answer don't count.
  class NextMonth
    def initialize(coach_profile, now:)
      @coach = coach_profile
      @now = now.in_time_zone
      @from = @now.beginning_of_month + 1.month
      @range = @from...(@from + 1.month)
    end

    # {title, rows: [{label, cents, line}], note}, or nil when nothing is planned.
    def call
      expected = ExpectedEarnings.new(@coach, now: @now)
      weekly, other = expected.lessons(@range).partition { |lesson, _| lesson.recurring_series_id }
      weekly_cents = total(weekly) + total(to_come)
      other_cents = total(other) + expected.class_cents(@range)
      away_cents = total(away)
      rows = [ row("Weekly lessons", weekly_cents + away_cents), row("Other lessons and classes", other_cents),
               row("Students on holiday", -away_cents) ].reject { _1[:cents].zero? }
      return if rows.empty?

      { title: "#{month} looks like #{Copy.money(weekly_cents + other_cents)}", rows: rows, note: away_note }
    end

    private

    def month = @from.strftime("%B")
    def total(list) = list.sum { |_, cents| cents }
    def row(label, cents) = { label: label, cents: cents, line: Copy.signed_money(cents) }

    # "Lisa and Marcus are away for part of January."
    def away_note
      names = away.map { |series, _| Copy.first_name(series.learner.name) }.uniq.sort
      return if names.empty?

      "#{names.to_sentence(two_words_connector: ' and ', last_word_connector: ' and ')} #{names.one? ? 'is' : 'are'} away for part of #{month}."
    end

    # [[series, cents]]: the weeks to come whose lessons aren't made yet, and the ones a student's
    # holiday takes out, made or not.
    def to_come = weeks[true] || []
    def away = weeks[false] || []

    def weeks
      @weeks ||= all_series.flat_map { weeks_of(_1) }.group_by(&:first).transform_values { |list| list.map { |_, *rest| rest } }
    end

    # [[whether it happens, series, cents]]
    def weeks_of(series)
      occurrences = Series::Occurrences.new(series)
      shown = occurrences.between(@range.begin, @range.end)
      made = occurrences.lessons_for(shown)
      reasons = series.series_weeks.to_h { [ _1.usual_starts_at, _1.reason ] }
      shown.filter_map do |week|
        happens = happens?(week, made[week.usual_starts_at], reasons[week.usual_starts_at], series)
        [ happens, series, cents_of(series, week) ] unless happens.nil?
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

    def cents_of(series, week)
      minutes = ((week.ends_at - week.starts_at) / 60).round
      Fees.coach_receives_cents(Lesson.price_cents_for(series.rate_for(week.starts_at), minutes) + series.surcharge_cents)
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
