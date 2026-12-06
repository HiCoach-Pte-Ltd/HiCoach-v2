module Coach
  # The reschedule picker for one lesson (plan, "Calls made"): seven days of the coach's slots from
  # `from` (today by default, at most 27 days ahead), each slot as long as the lesson (FreeSlots),
  # with next_free_date when none of the seven days has a free slot. Only "This lesson only" for now;
  # a series change (until, all_later) comes with slice 2, Task 10.
  class RescheduleOptions
    DAYS = 7
    LAST_FROM_DAYS = 27
    SCOPES = %w[this_lesson].freeze

    # The last date the picker ever shows (the last day of the page that starts 27 days ahead).
    def self.last_date(now)
      now.in_time_zone.to_date + LAST_FROM_DAYS + DAYS - 1
    end

    # Whether the picker offers this time as a free slot for moving the lesson.
    def self.offered?(coach_profile, lesson, starts_at, now:)
      date = starts_at.in_time_zone.to_date
      return false unless (now.in_time_zone.to_date..last_date(now)).cover?(date)

      iso = LessonCard.iso(starts_at)
      FreeSlots.new(coach_profile, date: date, length_minutes: lesson.duration_minutes, now: now, ignore_lesson: lesson)
               .call[:slots].any? { _1[:starts_at] == iso && _1[:state] == "free" }
    end

    # The refusal for a lesson the coach can't move: not confirmed, or started.
    def self.refuse_unless_reschedulable!(lesson, now)
      return if lesson.status == "confirmed" && lesson.starts_at > now

      raise ::Requests::Refused.new("not_reschedulable", Copy.refusal("not_reschedulable"))
    end

    # from: a Date or nil (today).
    def initialize(coach_profile, lesson, from: nil, scope: "this_lesson", now: Time.current)
      @coach = coach_profile
      @lesson = lesson
      @now = now
      @today = now.in_time_zone.to_date
      @from = from || @today
      @scope = scope.presence || "this_lesson"
    end

    # Raises ::Requests::Refused: invalid_scope, not_reschedulable, invalid_date.
    def call
      raise ::Requests::Refused.new("invalid_scope", Copy.refusal("invalid_scope")) unless SCOPES.include?(@scope)

      self.class.refuse_unless_reschedulable!(@lesson, @now)
      unless (@today..(@today + LAST_FROM_DAYS)).cover?(@from)
        raise ::Requests::Refused.new("invalid_date", Copy.refusal("picker_date"))
      end

      diary = FreeSlots::Diary.new(@coach, from: @from, to: self.class.last_date(@now))
      days = (@from...(@from + DAYS)).map { day(_1, diary) }
      { lesson: LessonCard.call(@lesson),
        scope: @scope,
        scope_line: RescheduleLines.scope_line(@lesson),
        days: days,
        next_free_date: (next_free_date(diary) unless days.any? { free?(_1[:slots]) }) }
    end

    private

    def slots_on(date, diary)
      FreeSlots.new(@coach, date: date, length_minutes: @lesson.duration_minutes, now: @now,
                            ignore_lesson: @lesson, diary: diary).call
    end

    def day(date, diary)
      result = slots_on(date, diary)
      { date: date.iso8601, day_off: result[:hours].empty?, hours: result[:hours], slots: result[:slots] }
    end

    def free?(slots) = slots.any? { _1[:state] == "free" }

    # The first date after the page with a free slot, up to the last date the picker shows, or nil.
    def next_free_date(diary)
      ((@from + DAYS)..self.class.last_date(@now)).find { free?(slots_on(_1, diary)[:slots]) }&.iso8601
    end
  end
end
