module Coach
  # "Lost to weather, by time of day" on Stats (spec, "Earnings dashboard", "Weather patterns"), over
  # the months the graphs draw, because one month has too few lessons to show a pattern. Month by month
  # is on "Earnings", among what was lost.
  class WeatherHours
    PARTS = [ [ "Morning", "before 12 pm", 0...12 ], [ "Afternoon", "12 pm to 5 pm", 12...17 ], [ "Evening", "after 5 pm", 17...24 ] ].freeze

    def initialize(coach_profile, period:)
      @coach = coach_profile
      @months = period.months
    end

    # {note: "Jan 2026 to Dec 2026", rows: [{label, note, line: "-S$76.28", lessons: "1 lesson", percent}]}, or
    # nil when weather took nothing. percent is beside the largest amount, for the bar.
    def call
      range = @months.first.in_time_zone...(@months.last >> 1).in_time_zone
      lost = LostLessons.new(@coach, range: range).call.select { _1.reason == "weather" }
      return if lost.empty?

      split = PARTS.map { |label, note, hours| [ label, note, lost.select { hours.cover?(_1.starts_at.hour) } ] }
      most = split.map { |_, _, list| list.sum(&:cents) }.max
      rows = split.map do |label, note, list|
        cents = list.sum(&:cents)
        { label: label, note: note, line: cents.zero? ? "None" : "-#{Copy.money(cents)}", lessons: list.size == 1 ? "1 lesson" : "#{list.size} lessons",
          percent: (cents * 100.0 / most).round }
      end
      { note: [ @months.first, @months.last ].uniq.map { _1.strftime("%b %Y") }.join(" to "), rows: rows }
    end
  end
end
