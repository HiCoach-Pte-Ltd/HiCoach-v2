module Coach
  # The coach's weekly hours (design Setup-hours): the times students can book, as blocks on each
  # weekday. Saving replaces the whole week (a weekday not sent is a day off), or only the days the coach
  # changed. Lessons already booked stay where they are.
  #
  # A block starts and ends on the hour or half hour, is at least an hour long (lessons are booked by
  # the hour) and doesn't overlap another block that day; up to 6 blocks a day. Blocks that touch are kept as
  # one, as the import from v1 keeps them: a lesson has to fit inside one block, so with 9 to 12 and 12 to 3
  # kept apart nobody could book 11:30.
  #
  # A date brought from the old app with hours of its own (SingleDateHours) is listed under the week until it is over. The
  # coach can go back to the usual hours on it; saving the week leaves it as it is.
  class WeeklyHours
    WEEKDAYS = %w[Mon Tue Wed Thu Fri Sat Sun].freeze
    MAX_BLOCKS = 6
    SHORTEST_MINUTES = 60

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @today = now.in_time_zone.to_date
    end

    def call
      by_day = @coach.weekly_availabilities.order(:start_minute).group_by(&:weekday)
      { days: (1..7).map { |weekday| day(weekday, by_day.fetch(weekday, [])) },
        line: "Students book lessons inside these times. Tap a day to change it, or to use its hours on other days.",
        other_dates: other_dates,
        calendar_connected: @coach.user.calendar_connections.exists? }
    end

    # days: [{weekday: 1..7, blocks: [{starts: "07:00", ends: "10:00"}]}]. changed: the weekdays the coach changed on
    # their screen; the others stay as they are now, as another phone may have changed them since (nil: all). Returns call.
    def replace!(days, changed: nil)
      changed = (1..7).to_a & (changed.is_a?(Array) ? changed : (1..7).to_a)
      blocks = read(days).select { |weekday, _from, _to| changed.include?(weekday) }
      CoachLock.with(@coach) do
        @coach.weekly_availabilities.where(weekday: changed).delete_all
        blocks.each { |weekday, from, to| @coach.weekly_availabilities.create!(weekday: weekday, start_minute: from, end_minute: to) }
      end
      @coach.weekly_availabilities.reset
      call
    end

    # The coach's usual hours again on that date ("2027-02-01"). One already gone back changes nothing. Returns call.
    def use_usual!(date)
      CoachLock.with(@coach) { @coach.single_date_hours.where(on: Date.iso8601(date.to_s)).delete_all }
      @coach.single_date_hours.reset
      call
    rescue ArgumentError
      refuse("Send the date as 2027-02-01.")
    end

    private

    # [{date: "2027-02-01", name: "Mon 1 Feb", hours: "9:00 am – 10:00 am"}], from today on.
    def other_dates
      @coach.single_date_hours.select { _1.on >= @today }.map(&:on).uniq.sort.map do |date|
        { date: date.iso8601, name: Copy.day(date), hours: @coach.hours_on(date).map { |from, to| label(from, to) }.join(", ") }
      end
    end

    def day(weekday, rows)
      { weekday: weekday, name: WEEKDAYS[weekday - 1],
        blocks: rows.map { { starts: hh_mm(_1.start_minute), ends: hh_mm(_1.end_minute), label: label(_1.start_minute, _1.end_minute) } },
        line: rows.empty? ? "Day off" : nil }
    end

    def label(from, to) = "#{clock(from)} – #{clock(to)}"

    # 420 -> "7:00 am"; 1440 -> "12:00 am" (midnight, the end of the day).
    def clock(minute) = Copy.time(Date.new(2026, 1, 1).in_time_zone + minute.minutes)

    def hh_mm(minute) = format("%02d:%02d", minute / 60, minute % 60)

    # [[weekday, start_minute, end_minute], ...], or refused (invalid_hours) with what is wrong.
    def read(days)
      refuse("Send the week as a list of days.") unless days.is_a?(Array)
      days = days.map { _1.respond_to?(:to_unsafe_h) ? _1.to_unsafe_h : _1 }
      refuse("Send each day once, as a weekday from 1 (Monday) to 7 (Sunday).") unless days.all? { valid_day?(_1) } &&
                                                                                  days.map { _1["weekday"] }.uniq.size == days.size

      days.flat_map do |d|
        name = WEEKDAYS[d["weekday"] - 1]
        blocks = Array(d["blocks"]).map { block(_1, name) }.sort
        refuse("#{name} has more than #{MAX_BLOCKS} blocks of hours.") if blocks.size > MAX_BLOCKS
        refuse("Two blocks of hours on #{name} overlap.") if blocks.each_cons(2).any? { |a, b| b[0] < a[1] }

        blocks.slice_when { |a, b| a[1] < b[0] }.map { |run| [ d["weekday"], run.first[0], run.last[1] ] }
      end
    end

    def valid_day?(d)
      d.is_a?(Hash) && d["weekday"].is_a?(Integer) && (1..7).cover?(d["weekday"]) && (d["blocks"].nil? || d["blocks"].is_a?(Array))
    end

    def block(value, name)
      value = value.to_unsafe_h if value.respond_to?(:to_unsafe_h)
      from = minute_of(value.is_a?(Hash) ? value["starts"] : nil)
      to = minute_of(value.is_a?(Hash) ? value["ends"] : nil)
      unless from && to && to - from >= SHORTEST_MINUTES
        refuse("Each block of hours on #{name} needs to start and end on the hour or half hour, and be at least an hour long.")
      end
      [ from, to ]
    end

    # "07:30" -> 450; "24:00" (the end of the day) -> 1440; nil unless on the hour or half hour.
    def minute_of(text)
      match = /\A(\d{2}):(00|30)\z/.match(text.to_s)
      return unless match

      minute = match[1].to_i * 60 + match[2].to_i
      minute if minute <= WeeklyAvailability::MINUTES_IN_DAY
    end

    def refuse(message)
      raise ::Requests::Refused.new("invalid_hours", message)
    end
  end
end
