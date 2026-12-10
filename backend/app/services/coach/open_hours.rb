module Coach
  # How full a coach's schedule was (decided 10 Dec 2026): the share of their open hours that had a
  # lesson or a group class in them. Open hours are the weekly hours as they are set now, without the
  # coach's holidays and the times they were busy in Google Calendar; a lesson given in such a time
  # still counts as open and taken. Lessons outside the weekly hours count for neither. Nothing after
  # now counts, nor before the coach's first lesson.
  class OpenHours
    def initialize(coach_profile, taught:, now:)
      @coach = coach_profile
      @taught = taught
      @now = now.in_time_zone
    end

    # 64 (a whole percentage) for these Singapore dates, or nil when no hour was open.
    def percent(from, to)
      open = taken = 0
      return unless @taught.first_on

      ([ from, @taught.first_on ].max..[ to, @now.to_date ].min).each do |date|
        day_open, day_taken = day(date)
        open += day_open
        taken += day_taken
      end
      (taken * 100.0 / open).round if open.positive?
    end

    private

    # [open, taken] seconds on one date.
    def day(date)
      return [ 0, 0 ] if holidays.any? { |starts_on, ends_on| (starts_on..ends_on).cover?(date) }

      midnight = date.in_time_zone
      lessons = lessons_on.fetch(date, [])
      blocks = hours.fetch(date.cwday, []).map { [ midnight + _1.start_minute.minutes, [ midnight + _1.end_minute.minutes, @now ].min ] }
      taken = blocks.sum { |from, to| covered(lessons, from, to) }
      busy_only = blocks.sum { |from, to| covered(lessons + busy, from, to) } - taken
      [ blocks.sum { |from, to| [ to - from, 0 ].max } - busy_only, taken ]
    end

    # How many seconds of from..to the spans cover, counting an overlap once.
    def covered(spans, from, to)
      reached = from
      spans.map { |a, b| [ [ a, from ].max, [ b, to ].min ] }.select { |a, b| b > a }.sort.sum(0) do |a, b|
        start = [ a, reached ].max
        next 0 unless b > start

        reached = b
        b - start
      end
    end

    def hours = @hours ||= @coach.weekly_availabilities.to_a.group_by(&:weekday)
    def holidays = @holidays ||= CoachHoliday.where(coach_profile: @coach).pluck(:starts_on, :ends_on)
    def lessons_on = @lessons_on ||= @taught.rows.group_by { _1.starts_at.to_date }.transform_values { |rows| rows.map { [ _1.starts_at, _1.ends_at ] } }

    def busy
      @busy ||= if @coach.user.calendar_connections.exists?
        @coach.user.calendar_busy_blocks.where(starts_at: ..@now).pluck(:starts_at, :ends_at).map { |a, b| [ a.in_time_zone, b.in_time_zone ] }
      else
        []
      end
    end
  end
end
