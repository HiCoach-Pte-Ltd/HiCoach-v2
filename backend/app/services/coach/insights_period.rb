module Coach
  # The period the "Earnings" screen shows (docs/requirements.md, "Earnings dashboard"): a calendar
  # month ("2026-12", what it opens on), the last 3 or 12 months with this one ("3m", "12m"), a
  # calendar year ("2026") or all time ("all"). Dates are Singapore dates; nothing before the coach's
  # first month (first_on: the day of their first earning or lesson) can be picked.
  class InsightsPeriod
    MONTH = /\A\d{4}-(0[1-9]|1[0-2])\z/

    attr_reader :key, :from, :to

    # The period asked for, from the coach's first earning or lesson.
    def self.for(coach_profile, key, taught:, now:)
      first_earned_on = coach_profile.coach_earnings.minimum(:earned_at)&.in_time_zone&.to_date
      new(key, first_on: [ first_earned_on, taught.first_on ].compact.min, today: now.to_date)
    end

    def initialize(key, first_on:, today:)
      @today = today
      @first_month = [ first_on || today, today ].min.beginning_of_month
      @key = offered?(key) ? key : month_key(this_month)
      @from, @to = dates
    end

    # What Earnings and Stats both start with.
    def header
      { period: key, title: title, earlier: link(earlier), later: link(later), choices: choices.map { link(_1) } }
    end

    # The times the period covers.
    def range = @from.in_time_zone...(@to + 1).in_time_zone

    # Whether today is in it, so it isn't over.
    def now? = (@from..@to).cover?(@today)
    def month? = MONTH.match?(@key)

    # "December 2026", "Last 3 months", "2026", "All time".
    def title
      case @key
      when "3m" then "Last 3 months"
      when "12m" then "Last 12 months"
      when "all" then "All time"
      when MONTH then @from.strftime("%B %Y")
      else @key
      end
    end

    # "this month", "in November 2026", "in the last 3 months", "in 2026", "in total".
    def words
      case @key
      when "3m", "12m" then "in the #{title.downcase}"
      when "all" then "in total"
      else month? && now? ? "this month" : "in #{title}"
      end
    end

    # The first days of the months the month-by-month graphs draw: the period's own when it has more
    # than 3, else the 12 that end with it, so there is something to compare it with.
    def months
      last = [ @to, @today ].min.beginning_of_month
      first = month? || @key == "3m" ? last << 11 : @from
      months_between([ first, @first_month ].max, last)
    end

    # The month or year before and after, [key, title], or nil where there is none.
    def earlier = step(-1)
    def later = step(1)

    # What the picker offers, [key, title].
    def choices
      years = @today.year.downto(@first_month.year).map { [ _1.to_s, _1.to_s ] }
      [ [ month_key(this_month), "This month" ], [ "3m", "Last 3 months" ], [ "12m", "Last 12 months" ], *years, [ "all", "All time" ] ]
    end

    # Every month from the coach's first to the last one that is over.
    def full_months = months_between(@first_month, this_month << 1)

    private

    def link(key_and_title) = key_and_title && { key: key_and_title.first, label: key_and_title.last }
    def this_month = @today.beginning_of_month
    def month_key(date) = date.strftime("%Y-%m")

    def months_between(first, last)
      first > last ? [] : (0..((last.year * 12 + last.month) - (first.year * 12 + first.month))).map { first >> _1 }
    end

    def offered?(key)
      case key
      when "3m", "12m", "all" then true
      when MONTH then (@first_month..this_month).cover?(Date.strptime(key, "%Y-%m"))
      when /\A\d{4}\z/ then (@first_month.year..@today.year).cover?(key.to_i)
      end
    end

    def dates
      case @key
      when "3m" then [ this_month << 2, this_month.end_of_month ]
      when "12m" then [ this_month << 11, this_month.end_of_month ]
      when "all" then [ @first_month, this_month.end_of_month ]
      when MONTH then Date.strptime(@key, "%Y-%m").then { [ _1, _1.end_of_month ] }
      else [ Date.new(@key.to_i, 1, 1), Date.new(@key.to_i, 12, 31) ]
      end
    end

    def step(by)
      return if %w[3m 12m all].include?(@key)

      key = month? ? month_key(@from >> by) : (@key.to_i + by).to_s
      [ key, month? ? (@from >> by).strftime("%B %Y") : key ] if offered?(key)
    end
  end
end
