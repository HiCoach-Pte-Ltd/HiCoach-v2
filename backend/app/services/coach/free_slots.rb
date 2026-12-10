module Coach
  # The coach's slots on one Singapore date, as the reschedule picker shows them (plan, "Calls
  # made"): they start on the hour inside the coach's weekly hours, are as long as the lesson, fit in
  # one block of hours, and have not started. Each says what takes it:
  #   free     nothing
  #   lesson   a confirmed lesson or a lesson link waiting for the student (named), or a group class
  #            with a student in it (learner_name is then the class's title)
  #   series   a time an active series holds beyond its created lessons (Series::Holds, named)
  #   busy     Google Calendar busy time (while a calendar is connected)
  #   holiday  one of the coach's holidays (whole days)
  #   travel   too close to a lesson or class to leave the coach's travel time (travel_minutes)
  #   current  the lesson being moved, at its exact current time (ignore_lesson, named); any other
  #            slot ignores it, since that time is free once it moves (a 90-minute lesson can move an
  #            hour earlier or later)
  # ignore_series: a series being changed for a period or for good, whose hold takes nothing (its
  # weeks move too). ignore_lessons: lesson ids that take nothing at all (a series change's lessons
  # that move with it).
  # A request waiting for the coach takes nothing (spec: it does not block its time).
  # travel_minutes: the gap to leave before and after every lesson and class (spec, "Smart scheduling
  # with travel time"). Where a student picks a time it is the coach's setting; the coach's own
  # pickers leave it at 0, since a coach may put lessons back to back. Google Calendar busy time has
  # no gap. Minimum notice is the caller's to apply.
  class FreeSlots
    LESSON_STATUSES = %w[confirmed waiting_for_student].freeze
    # The shortest time hours_to_book offers (Joshua, 11 Dec 2026).
    SHORTEST = 30.minutes

    # diary: a Diary covering the date, to read many dates with one set of queries.
    def initialize(coach_profile, date:, length_minutes:, now:, ignore_lesson: nil, ignore_series: nil, ignore_lessons: [], diary: nil,
                   travel_minutes: 0)
      @coach = coach_profile
      @date = date
      @length = length_minutes
      @travel = travel_minutes.minutes
      @now = now
      @ignore_lesson = ignore_lesson
      @diary = diary || Diary.new(coach_profile, from: date, to: date, except_series: ignore_series, except_lessons: ignore_lessons)
      raise ArgumentError, "the diary does not cover #{date}" unless @diary.covers?(date)
    end

    # {hours: [{starts_at, ends_at}], slots: [{starts_at, ends_at, state, learner_name}]}, times ISO 8601.
    def call
      blocks = @diary.hours_on(@date)
      { hours: blocks.map { |from, to| { starts_at: iso(at(from)), ends_at: iso(at(to)) } },
        slots: slot_times(blocks).map { |starts_at| slot(starts_at, starts_at + @length.minutes) } }
    end

    # Whether the time, at any minute and of any length, could be had: on this date, inside one block
    # of the weekly hours, not started, and nothing that takes a slot overlaps it (the same rules as
    # the slots; the lesson being moved takes only its exact current time, as `current`).
    def free?(starts_at, ends_at)
      raise ArgumentError, "#{starts_at} is not on #{@date}" unless starts_at.in_time_zone.to_date == @date
      return false unless starts_at < ends_at && starts_at > @now
      return false unless fits_in_one_block?(@diary.hours_on(@date), starts_at, ends_at)

      state_of(starts_at, ends_at).first == "free"
    end

    # What a student can book: the free slots as [starts_at, ends_at], each shortened where the travel
    # gap runs into it ("2 pm to 3 pm" after a lesson that ends at 2 pm, with 15 minutes of travel, is
    # 2:15 pm to 3 pm). One left with less than SHORTEST isn't offered.
    def hours_to_book
      slot_times(@diary.hours_on(@date)).filter_map do |starts_at|
        ends_at = starts_at + @length.minutes
        next unless [ "free", "travel" ].include?(state_of(starts_at, ends_at).first)

        before, after = commitments_near(starts_at, ends_at).partition { |from, _| from < starts_at }
        from = [ starts_at, *before.map { |_, ended_at| ended_at + @travel } ].max
        to = [ ends_at, *after.map { |next_at, _| next_at - @travel } ].min
        [ from, to ] if to - from >= SHORTEST
      end
    end

    private

    # The lessons and classes less than the travel time away from the time.
    def commitments_near(starts_at, ends_at)
      return [] if @travel.zero?

      @diary.commitments(starts_at - @travel, ends_at + @travel, except_lesson: @ignore_lesson)
    end

    def at(minute) = @date.in_time_zone + minute.minutes
    def iso(time) = LessonCard.iso(time)

    # Every on-the-hour start whose whole length fits in one block, not started, earliest first.
    def slot_times(blocks)
      blocks.flat_map { |from, to| ((from + 59) / 60 * 60).step(to - 1, 60).map { at(_1) } }
            .uniq.select { _1 > @now && fits_in_one_block?(blocks, _1, _1 + @length.minutes) }.sort
    end

    def fits_in_one_block?(blocks, starts_at, ends_at)
      blocks.any? { |from, to| at(from) <= starts_at && ends_at <= at(to) }
    end

    def slot(starts_at, ends_at)
      state, learner_name = state_of(starts_at, ends_at)
      { starts_at: iso(starts_at), ends_at: iso(ends_at), state: state, learner_name: learner_name }
    end

    def state_of(starts_at, ends_at)
      return [ "holiday", nil ] if @diary.holiday_on?(@date)

      lessons = @diary.lessons_overlapping(starts_at, ends_at)
      moving, others = lessons.partition { @ignore_lesson && _1.id == @ignore_lesson.id }
      return [ "current", moving.first.learner.name ] if moving.any? { _1.starts_at == starts_at }
      return [ "lesson", others.first.learner.name ] if others.any?

      group_class = @diary.class_overlapping(starts_at, ends_at)
      return [ "lesson", group_class.shown_title ] if group_class

      holder = @diary.holder(starts_at, ends_at)
      return [ "series", holder.learner.name ] if holder
      return [ "busy", nil ] if @diary.busy?(starts_at, ends_at)
      return [ "travel", nil ] if commitments_near(starts_at, ends_at).any?

      [ "free", nil ]
    end

    # Everything that takes time in the coach's diary for a range of Singapore dates (from and to
    # both included), read with a fixed number of queries; each slot is then checked in memory.
    # except_series: a series whose hold takes nothing (one being changed); except_lessons: ids of
    # lessons that take nothing (they move with it).
    class Diary
      def initialize(coach_profile, from:, to:, except_series: nil, except_lessons: [])
        @coach = coach_profile
        @except_series = except_series
        @from = from
        @to = to
        range_start = from.in_time_zone
        range_end = (to + 1).in_time_zone
        @hours = coach_profile.weekly_availabilities.to_a.group_by(&:weekday)
        @lessons = Lesson.where(coach_profile: coach_profile, status: LESSON_STATUSES)
                         .where("starts_at < ? AND ends_at > ?", range_end, range_start).where.not(id: except_lessons).includes(:learner).to_a
        @classes = GroupClass.holding_time.where(coach_profile: coach_profile).where("starts_at < ? AND ends_at > ?", range_end, range_start)
                             .includes(:sport).to_a
        @holidays = CoachHoliday.where(coach_profile: coach_profile).where("starts_on <= ? AND ends_on >= ?", to, from).to_a
        @busy = coach_profile.user.calendar_connections.exists? ? busy_blocks(range_start, range_end) : []
      end

      def covers?(date) = (@from..@to).cover?(date)

      # The weekly hours on that date's weekday, as [start_minute, end_minute] pairs, earliest first.
      def hours_on(date)
        @hours.fetch(date.cwday, []).map { [ _1.start_minute, _1.end_minute ] }.sort
      end

      def holiday_on?(date)
        @holidays.any? { _1.starts_on <= date && date <= _1.ends_on }
      end

      def lessons_overlapping(starts_at, ends_at)
        @lessons.select { Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) }
      end

      # The group class holding that time, or nil: a one-off class with a student in it, a week of
      # a weekly class, or a weekly class in a week not made yet (read once, on first use).
      def class_overlapping(starts_at, ends_at)
        @classes.find { Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) } || weekly_holds.holder(starts_at, ends_at)
      end

      def weekly_holds
        @weekly_holds ||= GroupClasses::WeeklyHolds.checker(@coach)
      end

      # [starts_at, ends_at] of every lesson, group class and weekly hold sharing a minute with the time.
      def commitments(starts_at, ends_at, except_lesson: nil)
        lessons = lessons_overlapping(starts_at, ends_at).reject { except_lesson && _1.id == except_lesson.id }
        classes = @classes.select { Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) }
        (lessons + classes).map { [ _1.starts_at, _1.ends_at ] } + weekly_holds.times(starts_at, ends_at) + series_holds.times(starts_at, ends_at)
      end

      def busy?(starts_at, ends_at)
        @busy.any? { Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) }
      end

      # The active series holding the time, or nil (read once, on first use).
      def holder(starts_at, ends_at) = series_holds.holder(starts_at, ends_at)

      def series_holds
        @series_holds ||= Series::Holds.checker(@coach, except: @except_series)
      end

      private

      def busy_blocks(range_start, range_end)
        @coach.user.calendar_busy_blocks.where("starts_at < ? AND ends_at > ?", range_end, range_start).to_a
      end
    end
  end
end
