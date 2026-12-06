module Coach
  # Another time for one later week of a series change (decided 6 Dec 2026, "Suggesting another
  # time"): the week is known by its usual date, and its new time is its usual start shifted as the
  # change shifts this lesson (starts_at: this lesson's new time). Suggestions come first
  # (Suggestions::OtherTimes, inside the Monday-to-Sunday week holding the new time); then that
  # week's days, where the coach can pick any free time of the lesson's length. The week's own lesson
  # and the series' own hold take nothing, as they move with the change.
  class TakenWeekOptions
    # date: the week's usual date; starts_at: the new time chosen for this lesson.
    def initialize(coach_profile, lesson, date:, starts_at:, now:)
      @coach = coach_profile
      @lesson = lesson
      @date = date
      @starts_at = starts_at
      @now = now
    end

    # {date, title, suggestions: [{starts_at, ends_at, label}], days: [...]}. Raises
    # ::Requests::Refused: invalid_scope, not_reschedulable, reschedule_waiting, slot_not_offered (the
    # new time can't be read, or is a week or more from this week's usual start) and invalid_date.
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

    private

    def series = @lesson.recurring_series

    def check!
      return if @checked

      RescheduleOptions.refuse("invalid_scope") unless series
      RescheduleOptions.refuse_unless_reschedulable!(@lesson, @now)
      @offset = @starts_at && SeriesChangeOptions.offset_minutes(@lesson, @starts_at)
      RescheduleOptions.refuse("slot_not_offered") unless @offset
      RescheduleOptions.refuse("invalid_date") unless week
      @checked = true
    end

    def occurrences = @occurrences ||= Series::Occurrences.new(series)

    # The later week of the series known by the date, still following the pattern (not skipped or
    # moved on its own) and with its lesson, if made, still open; or nil. Keeps that lesson.
    def week
      return @week if defined?(@week)

      @week = nil
      return if @date <= @lesson.series_usual_starts_at.in_time_zone.to_date

      week = occurrences.for_usual(@date.in_time_zone + series.start_minute.minutes)
      return unless week&.status == "normal"

      lesson = occurrences.lesson_for(week)
      return if lesson && !Lesson::OPEN_STATUSES.include?(lesson.status)

      @week_lesson = lesson
      @week = week
    end

    def new_starts_at = @week.usual_starts_at + @offset.minutes
    def length = series.duration_minutes

    # The Monday-to-Sunday week holding the new time.
    def dates
      day = new_starts_at.to_date
      (day.beginning_of_week..day.end_of_week)
    end

    def open_week_lesson = @week_lesson

    def suggestions
      @suggestions ||= Suggestions::OtherTimes.new(@coach, starts_at: new_starts_at, ends_at: new_starts_at + length.minutes,
                                                           dates: dates, now: @now, ignore_lesson: open_week_lesson,
                                                           ignore_series: series, show_current: false).call
    end

    def diary
      @diary ||= FreeSlots::Diary.new(@coach, from: dates.first, to: dates.last, except_series: series)
    end

    def free_slots(date)
      FreeSlots.new(@coach, date: date, length_minutes: length, now: @now, ignore_lesson: open_week_lesson,
                            show_current: false, diary: diary)
    end

    def day(date)
      result = free_slots(date).call
      hours = result[:hours]
      { date: date.iso8601,
        day_off: hours.empty?,
        hours: hours,
        hours_line: RescheduleLines.hours(date, hours.map { [ Time.iso8601(_1[:starts_at]), Time.iso8601(_1[:ends_at]) ] }),
        slots: result[:slots].map { _1.merge(line: RescheduleLines.slot(_1[:state], _1[:learner_name])) },
        no_free_line: (RescheduleLines.no_free(date) if hours.any? && result[:slots].none? { _1[:state] == "free" }) }
    end
  end
end
