module Coach
  # Home's earnings trend (docs/requirements.md, "An earnings trend graph on Home"): what reached the
  # coach's wallet, after HiCoach's fee, week by week or month by month over the period the coach
  # picks. Counted as "Month to date" counts it (CoachEarning::COUNTS_AT, in Singapore time).
  class EarningsTrend
    DEFAULT = "12m".freeze
    WEEKS = 13
    MONTHS = 12

    # months: the first days of the months to show instead of a period (the "Earnings" screen).
    def initialize(coach_profile, period: nil, months: nil, now: Time.current)
      @coach = coach_profile
      @months = months
      @now = now.in_time_zone
      @period = periods.any? { _1[:key] == period } ? period : DEFAULT
    end

    def call
      points = buckets.map { |start| point(start) }
      full = points.reject { _1[:so_far] }
      # Beside the table of average months, one month alone is no average.
      full = [] if @months && full.one?
      total = points.sum { _1[:cents] }
      # To the whole dollar: it is a guide, not an amount paid.
      average = full.empty? ? nil : (full.sum { _1[:cents] }.to_f / full.size / 100).round * 100
      {
        period: @period,
        periods: periods,
        unit: unit,
        points: points,
        total_cents: total,
        total_line: points.empty? ? nil : "#{money(total)} #{period_words}#{', not counting the old app' if before_the_move?}",
        average_cents: average,
        average_line: average && "#{money(average)} a #{unit} on average#{", #{months_of(full)}" if unit == "month"}"
      }
    end

    private

    def periods
      @periods ||= [ { key: "3m", label: "3 months" }, { key: "12m", label: "12 months" } ] +
                   years.map { { key: _1.to_s, label: _1.to_s } } +
                   [ { key: "all", label: "All time" } ]
    end

    # The calendar years the coach has earned in, the newest first.
    def years
      return [] unless first_day
      today.year.downto(first_day.year).to_a
    end

    def unit
      @months.nil? && @period == "3m" ? "week" : "month"
    end

    def today
      @now.to_date
    end

    # The day of the coach's first earning, in Singapore; nil for a coach who has never earned.
    def first_day
      return @first_day if defined?(@first_day)
      @first_day = @coach.coach_earnings.first_counted_on
    end

    # The first day of each week or month shown, oldest first, none before the first earning.
    def buckets
      @buckets ||= first_day ? starts_shown : []
    end

    def starts_shown
      earliest = unit == "week" ? first_day.beginning_of_week(:monday) : first_day.beginning_of_month
      (@months || starts_of_period).select { _1 >= earliest }
    end

    def starts_of_period
      case @period
      when "3m"
        this_week = today.beginning_of_week(:monday)
        (WEEKS - 1).downto(0).map { this_week - _1.weeks }
      when "12m"
        (MONTHS - 1).downto(0).map { today.beginning_of_month << _1 }
      when "all"
        months_from(first_day.beginning_of_month)
      else
        months_from(Date.new(@period.to_i, 1, 1)).first(12)
      end
    end

    # Whether the period began before the coach was moved from the old app, whose months aren't in it. "Earnings" says
    # so itself, above its graph (MoneyPage::OLD_APP_LINE).
    def before_the_move?
      return false if @months || (moved_on = @coach.moved_on).nil?

      @period == "all" || starts_of_period.first < moved_on
    end

    def months_from(start)
      last = today.beginning_of_month
      months = []
      month = start
      while month <= last
        months << month
        month = month >> 1
      end
      months
    end

    def point(start)
      finish = unit == "week" ? start + 7 : start >> 1
      {
        starts_on: start.iso8601,
        label: label(start),
        long_label: long_label(start),
        cents: sums.fetch(start, 0),
        so_far: today >= start && today < finish
      }
    end

    # { first day of the week or month => cents }, for the weeks or months shown.
    def sums
      @sums ||= begin
        shown = buckets
        if shown.empty?
          {}
        else
          from = Time.zone.local(shown.first.year, shown.first.month, shown.first.day)
          @coach.coach_earnings.counted_in(from..)
                .group(Arel.sql("(date_trunc('#{unit}', #{CoachEarning::COUNTS_AT_LOCAL}))::date"))
                .sum(:amount_cents).transform_keys(&:to_date)
        end
      end
    end

    # Short, for under the graph: "Nov", or "Jan 2027" where a year begins within a period that
    # spans two; a week by its Monday, "5 Oct".
    def label(start)
      return start.strftime("%-d %b") if unit == "week"
      spans_years = buckets.first.year != buckets.last.year
      spans_years && (start.month == 1 || start == buckets.first) ? start.strftime("%b %Y") : start.strftime("%b")
    end

    # In full, for touching a point and for screen readers: "November 2026", "Week of 5 Oct".
    def long_label(start)
      return start.strftime("%B %Y") unless unit == "week"
      start.year == today.year ? "Week of #{start.strftime('%-d %b')}" : "Week of #{start.strftime('%-d %b %Y')}"
    end

    # Which months the average counts: "Feb to Dec", "Nov 2026 to Mar 2027" when the years differ, "Nov" for one.
    def months_of(full)
      first, last = full.values_at(0, -1).map { Date.iso8601(_1[:starts_on]) }
      [ first, last ].map { _1.strftime(first.year == last.year ? "%b" : "%b %Y") }.uniq.join(" to ")
    end

    # "S$4,820", and "-S$80" when a chargeback took a period below zero.
    def money(cents) = Copy.signed_money(cents)

    def period_words
      return "in these months" if @months

      case @period
      when "3m" then "in the last 3 months"
      when "12m" then "in the last 12 months"
      when "all" then "in total"
      else "in #{@period}"
      end
    end
  end
end
