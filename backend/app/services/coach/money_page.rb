module Coach
  # "Earnings" in the Wallet tab (docs/requirements.md, "Earnings dashboard"), over the
  # period the coach picks (InsightsPeriod). Every amount is what the coach receives, after HiCoach's
  # fee; the app works nothing out.
  class MoneyPage
    CLASSES_LINE = "Group classes aren't counted here.".freeze
    # Of a coach moved from the old app, whose earnings there v2 doesn't have.
    OLD_APP_LINE = "What you earned in the old app isn't counted here.".freeze

    def initialize(coach_profile, period: nil, now: Time.current)
      @coach = coach_profile
      @now = now.in_time_zone
      @taught = TaughtTime.new(coach_profile, now: @now)
      @period = InsightsPeriod.for(coach_profile, period, taught: @taught, now: @now)
    end

    def call
      @period.header.merge(
        headline: headline, figures: figures,
        trend: EarningsTrend.new(@coach, months: @period.months, now: @now).call,
        average: average, lost: lost,
        top_students: TopStudents.new(@coach, range: @period.range, now: @now).call,
        next_month: (NextMonth.new(@coach, now: @now).call if @period.now?)
      )
    end

    private

    # {label, line, more_line}: "Month to date", "S$1,084.60", "S$1,312.40 more expected". more_line is
    # nil for a period that is over and when nothing is booked. A period that began before the coach was moved
    # from the old app also says that what they earned there isn't in it.
    def headline
      more = @period.now? ? ExpectedEarnings.new(@coach, now: @now).cents(month_range(@now.to_date)) : 0
      { label: @period.month? && @period.now? ? "Month to date" : "Earned #{@period.words}",
        line: Copy.signed_money(earned(@period.range)),
        more_line: [ ("#{Copy.money(more)} more expected#{' this month' unless @period.month?}" if more.positive?),
                     (OLD_APP_LINE if moved_on && @period.from < moved_on) ].compact.join(". ").presence }
    end

    # The figures under it, [{value "64%", label "of open hours taken"}]. The first is left out for a
    # coach with no open hours in the period.
    def figures
      percent = OpenHours.new(@coach, taught: @taught, now: @now).past(@period.from, @period.to).lessons_percent
      minutes = @taught.minutes(@period.range)
      count = @taught.count(@period.range)
      [ ({ value: "#{percent}%", label: "of open hours taken" } if percent),
        { value: TaughtTime.hours(minutes), label: minutes == 60 ? "hour taught" : "hours taught" },
        { value: count.to_fs(:delimited), label: count == 1 ? "lesson given" : "lessons given" } ].compact
    end

    # The average month: {columns: ["Last 3", "Last 12"], rows: [{label, values}]}, whatever period is
    # shown, over the last 3 and 12 months that are over; nil before one is. Months that began before the
    # coach was moved from the old app are left out: v2 has their lessons and not what those earned.
    def average
      months = @period.full_months.reject { moved_on && _1 < moved_on }
      return if months.empty?

      spans = [ months.last(3), months.last(12) ].uniq
      { columns: spans.map { |span| span == months ? all_of(span) : "Last #{span.size}" },
        rows: [ average_row("Earned", spans, ->(range) { earned(range) }) { Copy.signed_money((_1 / 100.0).round * 100) },
                average_row("Hours taught", spans, ->(range) { @taught.minutes(range) }) { TaughtTime.hours(_1) },
                average_row("Lessons", spans, ->(range) { @taught.count(range) }) { _1.round.to_fs(:delimited) } ] }
    end

    def all_of(months) = months.one? ? months.first.strftime("%B") : "All #{months.size}"

    def average_row(label, spans, figure)
      { label: label, values: spans.map { |span| yield(span.sum { figure[month_range(_1)] }.to_f / span.size) } }
    end

    # What was lost: the period's total and reasons, the lessons behind them, and the same months as
    # the trend, so each reason can be seen month by month. reasons has every reason with something
    # lost in those months or the period. classes_line: for a coach with group classes then, that a class rained
    # off or cancelled isn't among them (LostLessons); nil for the others.
    def lost
      months = @period.months
      range = [ @period.from, months.first ].min.in_time_zone...[ @period.to + 1, months.last >> 1 ].max.in_time_zone
      all = LostLessons.new(@coach, range: range).call
      here = all.select { @period.range.cover?(_1.starts_at) }
      total = here.sum(&:cents)
      { title: total.zero? ? "Nothing lost #{@period.words}" : "Lost #{@period.words}: #{Copy.money(total)}",
        classes_line: (CLASSES_LINE if GroupClass.exists?(coach_profile: @coach, starts_at: range)),
        months: lost_months(months, all), reasons: lost_reasons(all, here), lessons: here.map { lost_lesson(_1) } }
    end

    def lost_months(months, all)
      by_month = all.group_by { _1.starts_at.to_date.beginning_of_month }
      months.map do |month|
        list = by_month.fetch(month, [])
        { label: month.strftime("%b"), long_label: month.strftime("%B %Y"), cents: list.sum(&:cents),
          by_reason: list.group_by(&:reason).transform_values { |lost| lost.sum(&:cents) } }
      end
    end

    def lost_reasons(all, here)
      LostLessons::REASONS.select { |key, _| all.any? { _1.reason == key } }.map do |key, label|
        { key: key, label: label, line: Copy.money(here.select { _1.reason == key }.sum(&:cents)), note: LostLessons::NOTES[key] }
      end
    end

    def lost_lesson(lost)
      { lesson_id: lost.lesson_id, when: "#{Copy.day(lost.starts_at)}, #{Copy.time(lost.starts_at)}", learner_name: lost.learner_name,
        reason: LostLessons::REASONS.fetch(lost.reason), line: Copy.money(lost.cents) }
    end

    def moved_on = defined?(@moved_on) ? @moved_on : @moved_on = @coach.moved_on
    def earned(range) = @coach.coach_earnings.counted_in(range).sum(:amount_cents)
    def month_range(date) = date.beginning_of_month.in_time_zone...(date.beginning_of_month >> 1).in_time_zone
  end
end
