module Coach
  # Another time for one later week of a series change (decided 6 Dec 2026, "Suggesting another
  # time"): the week is known by its usual date, and its new time is its usual start shifted as the
  # change shifts this lesson (starts_at: this lesson's new time). Suggestions come first
  # (Suggestions::OtherTimes, inside the Monday-to-Sunday week holding the new time); then that
  # week's days, where the coach can pick any free time of the lesson's length. The series' own hold
  # and its lessons that move with the change (Series::TakenWeeks#moving_lesson_ids, this lesson's
  # and the covered weeks') take nothing; its other lessons do.
  class TakenWeekOptions
    # date: the week's usual date; starts_at: the new time chosen for this lesson; scope and until_on:
    # the change's. taken_weeks: the change's Series::TakenWeeks, when the caller (Propose) has read it
    # and already checked the scope, the lesson and the series; diary: a FreeSlots::Diary covering the
    # week's days, built with this class's except_series and except_lessons, to share one between weeks.
    def initialize(coach_profile, lesson, date:, starts_at:, scope:, now:, until_on: nil, taken_weeks: nil, diary: nil)
      @coach = coach_profile
      @lesson = lesson
      @date = date
      @starts_at = starts_at
      @scope = scope.presence || "this_lesson"
      @until_on = @scope == "until" ? until_on : nil
      @now = now
      @taken_weeks = taken_weeks
      @diary = diary
    end

    # {date, title, suggestions: [{starts_at, ends_at, label}], days: [...]}. Raises
    # ::Requests::Refused: invalid_scope, not_reschedulable, reschedule_waiting (named when a series
    # change waits), slot_not_offered (the new time can't be read, or is a week or more from this
    # week's usual start) and invalid_date (the until date, or a week the change doesn't cover).
    def call
      check!
      { date: @date.iso8601,
        title: RescheduleLines.week_title(new_starts_at),
        suggestions: suggestions.map do |s|
          { starts_at: LessonCard.iso(s.starts_at), ends_at: LessonCard.iso(s.ends_at), label: RescheduleLines.suggestion(s.starts_at) }
        end,
        days: dates.map { day(_1) } }
    end

    # Whether the week can be moved to this time: a suggestion, or a free slot of the week's days.
    def offered?(starts_at)
      check!
      return false unless starts_at

      suggestions.any? { _1.starts_at == starts_at } ||
        (dates.cover?(starts_at.in_time_zone.to_date) &&
          free_slots(starts_at.in_time_zone.to_date).call[:slots].any? { _1[:state] == "free" && _1[:starts_at] == LessonCard.iso(starts_at) })
    end

    # Has many weeks' options read one diary covering all their days (checked first), so sending many
    # weeks' other times costs a fixed number of queries.
    def self.share_diary(coach_profile, options)
      return if options.empty?

      options.each(&:check!)
      first = options.first
      days = options.flat_map { _1.dates.to_a }
      diary = FreeSlots::Diary.new(coach_profile, from: days.min, to: days.max, except_series: first.series, except_lessons: first.moving_lesson_ids)
      options.each { _1.use_diary(diary) }
    end

    def use_diary(diary) = @diary = diary

    # The Monday-to-Sunday week holding the week's new time (after check!).
    def dates
      day = new_starts_at.to_date
      (day.beginning_of_week..day.end_of_week)
    end

    def series = @lesson.recurring_series

    # The change's lessons that take nothing (after check!).
    def moving_lesson_ids = taken_weeks.moving_lesson_ids

    # Checks the request and finds the week; raises as call does.
    def check!
      return if @checked

      unless @taken_weeks
        SeriesChangeOptions.refuse_unless_series_change!(@lesson, @scope, @until_on)
        RescheduleOptions.refuse_unless_reschedulable!(@lesson, @now)
        RescheduleOptions.refuse_if_series_change_waiting!(@lesson, covering_only: false)
      end
      @offset = @starts_at && SeriesChangeOptions.offset_minutes(@lesson, @starts_at)
      RescheduleOptions.refuse("slot_not_offered") unless @offset
      @week = taken_weeks.weeks.find { _1.usual_starts_at.to_date == @date }
      RescheduleOptions.refuse("invalid_date") unless @week
      @checked = true
    end

    private

    def taken_weeks
      @taken_weeks ||= Series::TakenWeeks.new(series, from_lesson: @lesson, until_on: @until_on, now: @now)
    end

    def new_starts_at = @week.usual_starts_at + @offset.minutes
    def length = series.duration_minutes

    def suggestions
      @suggestions ||= Suggestions::OtherTimes.new(@coach, starts_at: new_starts_at, ends_at: new_starts_at + length.minutes,
                                                           dates: dates, now: @now, diary: diary).call
    end

    def diary
      @diary ||= FreeSlots::Diary.new(@coach, from: dates.first, to: dates.last, except_series: series, except_lessons: moving_lesson_ids)
    end

    def free_slots(date)
      FreeSlots.new(@coach, date: date, length_minutes: length, now: @now, diary: diary)
    end

    def day(date)
      result = free_slots(date).call
      hours = result[:hours]
      { date: date.iso8601,
        day_off: hours.empty?,
        holiday: diary.holiday_on?(date),
        hours: hours,
        hours_line: RescheduleLines.hours(date, hours.map { [ Time.iso8601(_1[:starts_at]), Time.iso8601(_1[:ends_at]) ] }),
        slots: result[:slots].map { _1.merge(line: RescheduleLines.slot(_1[:state], _1[:learner_name])) },
        no_free_line: (RescheduleLines.no_free(date) if hours.any? && result[:slots].none? { _1[:state] == "free" }) }
    end
  end
end
