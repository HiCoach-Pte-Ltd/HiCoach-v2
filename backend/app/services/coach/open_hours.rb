module Coach
  # How a coach's open hours were, or will be, used (decided 10 Dec 2026): lessons and group classes,
  # travel and free. Open hours are the weekly hours (for a day that is over, as they were on the day:
  # see below), without the coach's holidays and the times they are busy in Google Calendar; a lesson
  # given in such a time still counts as open and taken. Lessons outside the weekly hours count for none of it.
  #
  # Travel is what students can't book around each lesson: the coach's own travel time before and
  # after it (CoachProfile#travel_minutes). Between lessons the coach put back to back there is none.
  # A free gap too short for a lesson still counts as free.
  #
  # A day that is over is kept as it was on the day (Joshua, 17 Dec 2026): Coach::DayHours saves it
  # each night as a CoachDayHours, and from then on it is read from there, whatever the coach changes
  # later (weekly hours, holidays, travel time) and after its busy times are deleted. A day not saved
  # yet (today, and yesterday until the night's run) is worked out from what is there now.
  class OpenHours
    # Seconds of each.
    Split = Data.define(:lessons, :travel, :free) do
      def +(other) = with(lessons: lessons + other.lessons, travel: travel + other.travel, free: free + other.free)
      def open = lessons + travel + free
      # Whole percentages of the open hours, nil when no hour was open.
      def lessons_percent = percent(lessons)
      def travel_percent = percent(travel)

      private

      def percent(part) = ((part * 100.0 / open).round if open.positive?)
    end
    NONE = Split.new(lessons: 0, travel: 0, free: 0)

    def initialize(coach_profile, taught:, now:)
      @coach = coach_profile
      @taught = taught
      @now = now.in_time_zone
      @travel = coach_profile.travel_minutes.minutes
    end

    # These Singapore dates up to now, from the coach's first lesson.
    def past(from, to)
      past_dates(from, to).sum(NONE) do |date|
        saved(date)&.total || split(blocks(date, to: @now), lessons_on(date), busy_on(date))
      end
    end

    # From now to the end of that date: what is booked, the weekly times series and classes hold too.
    def ahead(to)
      today = @now.to_date
      diary = FreeSlots::Diary.new(@coach, from: today, to: to)
      (today..to).sum(NONE) do |date|
        booked = diary.commitments(date.in_time_zone - @travel, (date + 1).in_time_zone + @travel)
        split(blocks(date, from: @now), lessons_on(date) + booked, busy_on(date))
      end
    end

    # { [weekday 1 to 7, hour] => Split } for the same dates as past, in steps of so many hours (a
    # step 24 divides), only where an hour was open.
    def by_weekday_and_hour(from, to, step:)
      past_dates(from, to).each_with_object(Hash.new(NONE)) do |date, totals|
        hours = saved(date)&.hours || live_hours(date)
        hours.each_slice(step).with_index do |part, index|
          split = part.sum(NONE)
          totals[[ date.cwday, index * step ]] += split if split.open.positive?
        end
      end
    end

    # A date that is over, hour by hour, as CoachDayHours' columns: seconds of lessons, travel, free,
    # and busy (open time the calendar made unavailable, with no lesson in it).
    def day_columns(date)
      lessons = lessons_on(date)
      busy = busy_on(date)
      columns = { lessons_seconds: [], travel_seconds: [], free_seconds: [], busy_seconds: [] }
      hour_blocks(date).each do |parts|
        split = split(parts, lessons, busy)
        columns[:lessons_seconds] << split.lessons.round
        columns[:travel_seconds] << split.travel.round
        columns[:free_seconds] << split.free.round
        columns[:busy_seconds] << (covered(parts, lessons + busy) - split.lessons).round
      end
      columns
    end

    private

    # shortcut: reads every saved day of the coach at once (365 small rows a year); limit it by date if
    # the Stats page gets slow for coaches with many years.
    def saved(date)
      @saved ||= CoachDayHours.where(coach_profile: @coach).index_by(&:on)
      @saved[date]
    end

    def live_hours(date)
      lessons = lessons_on(date)
      busy = busy_on(date)
      hour_blocks(date, to: @now).map { split(_1, lessons, busy) }
    end

    # The open blocks of that date in each of its 24 hours, up to `to`.
    def hour_blocks(date, to: nil)
      day = blocks(date, to: to)
      midnight = date.in_time_zone
      (0...24).map { |hour| clip(day, midnight + hour.hours, midnight + (hour + 1).hours) }
    end

    def past_dates(from, to)
      first = @taught.first_on
      first ? ([ from, first ].max..[ to, @now.to_date ].min) : []
    end

    # The weekly hours on that date as times, none on a holiday, cut to from and to.
    def blocks(date, from: nil, to: nil)
      return [] if holidays.any? { |starts_on, ends_on| (starts_on..ends_on).cover?(date) }

      midnight = date.in_time_zone
      clip(hours.fetch(date.cwday, []).map { [ midnight + _1.start_minute.minutes, midnight + _1.end_minute.minutes ] },
           from || midnight, to || midnight + 1.day)
    end

    def split(blocks, lessons, busy)
      taken = covered(blocks, lessons)
      unavailable = covered(blocks, lessons + busy)
      with_travel = @travel.zero? ? unavailable : covered(blocks, lessons.map { |a, b| [ a - @travel, b + @travel ] } + busy)
      Split.new(lessons: taken, travel: with_travel - unavailable, free: blocks.sum { |a, b| b - a } - with_travel)
    end

    def clip(spans, from, to) = spans.map { |a, b| [ [ a, from ].max, [ b, to ].min ] }.select { |a, b| b > a }

    # How many seconds of the blocks the spans cover, counting an overlap once.
    def covered(blocks, spans)
      blocks.sum do |from, to|
        reached = from
        clip(spans, from, to).sort.sum(0) do |a, b|
          start = [ a, reached ].max
          next 0 unless b > start

          reached = b
          b - start
        end
      end
    end

    def hours = @hours ||= @coach.weekly_availabilities.to_a.group_by(&:weekday)
    def holidays = @holidays ||= CoachHoliday.where(coach_profile: @coach).pluck(:starts_on, :ends_on)

    def lessons_on(date)
      @lessons_on ||= @taught.since(first_not_saved).group_by { _1.starts_at.to_date }.transform_values { |rows| rows.map { [ _1.starts_at, _1.ends_at ] } }
      @lessons_on.fetch(date, [])
    end

    # Lessons are only looked at on days that aren't saved: today, and any day no night's run has saved.
    def first_not_saved = (@taught.first_on || @now.to_date).upto(@now.to_date).find { saved(_1).nil? } || @now.to_date

    def busy_on(date)
      @busy_on ||= {}
      @busy_on[date] ||= clip(busy, date.in_time_zone, (date + 1).in_time_zone)
    end

    def busy
      @busy ||= if @coach.user.calendar_connections.exists?
        @coach.user.calendar_busy_blocks.pluck(:starts_at, :ends_at).map { |a, b| [ a.in_time_zone, b.in_time_zone ] }
      else
        []
      end
    end
  end
end
