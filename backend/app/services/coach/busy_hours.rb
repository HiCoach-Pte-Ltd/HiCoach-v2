module Coach
  # "Busy and empty hours" in the coach's Stats (docs/requirements.md, "Earnings dashboard"): the week
  # in steps of 2 hours, each with how much of its open time had a lesson in it. One month has each
  # hour only 4 times, so for a month it looks at the 12 weeks that end with it.
  class BusyHours
    STEP = 2
    WEEKS = 12
    # How dark a square is, from 0 (never booked) to 4 (booked 88% of the time or more).
    LEVELS = [ 1, 38, 63, 88 ].freeze
    PARTS = { "mornings" => 0...12, "afternoons" => 12...18, "evenings" => 18...24 }.freeze

    def initialize(open_hours, period:, now:)
      @open_hours = open_hours
      @period = period
      @today = now.in_time_zone.to_date
    end

    # {note, summary, rows: [{label: "8 am", cells: [{level, line} or nil for a closed time, Monday
    # first]}]}, or nil before any open hour has passed.
    def call
      return if week.empty?

      { note: "How often each open hour was booked, #{span_words}.", summary: summary,
        rows: hours.map { |hour| { label: self.class.hour_name(hour), cells: (1..7).map { |weekday| cell(weekday, hour) } } } }
    end

    # 8 -> "8 am", 12 -> "12 pm", 24 -> "12 am".
    def self.hour_name(hour) = "#{(hour % 12).zero? ? 12 : hour % 12} #{hour % 24 < 12 ? 'am' : 'pm'}"

    private

    def week = @week ||= @open_hours.by_weekday_and_hour(from, to, step: STEP).select { |_, split| split.open.positive? }
    def to = [ @period.to, @today ].min
    def from = @period.month? ? to - (WEEKS * 7) + 1 : @period.from

    def span_words
      return @period.words unless @period.month?

      "in the #{WEEKS} weeks to #{to.year == @today.year ? to.strftime('%-d %b') : Copy.day_year(to)}"
    end

    def hours
      open = week.keys.map(&:last)
      (open.min..open.max).step(STEP)
    end

    def cell(weekday, hour)
      percent = week[[ weekday, hour ]]&.lessons_percent
      return unless percent

      often = { 0 => "never booked", 100 => "always booked" }.fetch(percent) { "booked #{percent}% of the time" }
      { level: LEVELS.count { percent >= _1 },
        line: "#{Copy::WEEKDAY_NAMES[weekday - 1]}, #{self.class.hour_name(hour)} to #{self.class.hour_name(hour + STEP)}: #{often}" }
    end

    # "Fullest on Saturday mornings, emptiest on Tuesday afternoons.", or nil when nothing stands out.
    def summary
      parts = week.each_with_object(Hash.new(OpenHours::NONE)) do |((weekday, hour), split), totals|
        totals[[ weekday, PARTS.find { |_, range| range.cover?(hour) }.first ]] += split
      end
      shares = parts.sort_by { |(weekday, part), _| [ weekday, PARTS.keys.index(part) ] }.map { |key, split| [ key, split.lessons_percent ] }
      fullest = shares.max_by(&:last)
      emptiest = shares.min_by(&:last)
      "Fullest on #{part_name(fullest)}, emptiest on #{part_name(emptiest)}." unless fullest.last == emptiest.last
    end

    def part_name(((weekday, part), _)) = "#{Copy::WEEKDAY_NAMES[weekday - 1]} #{part}"
  end
end
