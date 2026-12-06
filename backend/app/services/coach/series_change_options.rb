module Coach
  # The reschedule picker for changing a series from this lesson (spec, "Changing a series for a
  # period", decided 6 Dec 2026): "until" (to until_on, one of the series' next 26 usual dates, then
  # back to the usual time) or "all_later" (for good). The picker is RescheduleOptions' seven days,
  # with these differences:
  # - the series' own hold takes nothing (its weeks move too);
  # - a slot a week or more from this week's usual start is left out: a change moves each week by
  #   less than a week (SeriesPeriod), so it never lands on another week;
  # - a free slot whose new time another active series holds in a later week the change covers
  #   (beyond that series' created lessons) is that series' (`series`, named): it is not offered;
  # - every slot carries taken_weeks, the later weeks whose new time is taken (Series::TakenWeeks):
  #   they don't stop the change; each is skipped unless another time is picked for it (week options);
  # - for all_later, a free slot carries the line naming the new weekly time.
  class SeriesChangeOptions < RescheduleOptions
    SCOPES = %w[until all_later].freeze
    UNTIL_CHOICES = 26

    # The series' next 26 usual dates after the lesson's week: the dates a period can end on.
    def self.until_choices(lesson)
      first = lesson.series_usual_starts_at.in_time_zone.to_date
      (1..UNTIL_CHOICES).map { first + 7 * _1 }
    end

    # invalid_scope (not a series change, or a one-off lesson); invalid_date (until_on missing for
    # until, or not one of the until choices).
    def self.refuse_unless_series_change!(lesson, scope, until_on)
      refuse("invalid_scope") unless SCOPES.include?(scope) && lesson.recurring_series
      refuse("invalid_date") if scope == "until" && !until_choices(lesson).include?(until_on)
    end

    # The offset of a new start from the week's usual start, in minutes; nil when it is a week or more.
    def self.offset_minutes(lesson, starts_at)
      minutes = ((starts_at - lesson.series_usual_starts_at) / 60).round
      minutes if minutes.abs <= SeriesPeriod::MAX_OFFSET_MINUTES
    end

    # Whether the picker offers this time as a free slot for the change.
    def self.offered?(coach_profile, lesson, starts_at, scope:, until_on:, now:)
      date = starts_at.in_time_zone.to_date
      return false unless (now.in_time_zone.to_date..last_date(now)).cover?(date)

      new(coach_profile, lesson, scope: scope, until_on: until_on, from: date, now: now).slot_offered?(starts_at)
    end

    def initialize(coach_profile, lesson, scope:, until_on: nil, from: nil, now: Time.current)
      super(coach_profile, lesson, from: from, scope: scope, now: now)
      @until_on = @scope == "until" ? until_on : nil
    end

    # Whether the time is a free slot of this picker (the scope and until date already checked).
    def slot_offered?(starts_at)
      date = starts_at.in_time_zone.to_date
      @diary = FreeSlots::Diary.new(@coach, from: date, to: date, except_series: ignore_series)
      iso = LessonCard.iso(starts_at)
      slots_on(date)[:slots].any? { _1[:starts_at] == iso && _1[:state] == "free" }
    end

    private

    def refuse_unless_offered!
      self.class.refuse_unless_series_change!(@lesson, @scope, @until_on)
      self.class.refuse_unless_reschedulable!(@lesson, @now)
    end

    def series = @lesson.recurring_series
    def ignore_series = series
    def from_on = @lesson.series_usual_starts_at.in_time_zone.to_date

    def scope_line
      return RescheduleLines::ALL_LATER if @scope == "all_later"

      back = Series::Occurrences.new(series).pattern_start((@until_on + 7).in_time_zone + series.start_minute.minutes)
      RescheduleLines.period(from_on, @until_on, back)
    end

    def taken_weeks
      @taken_weeks ||= Series::TakenWeeks.new(series, from_lesson: @lesson, until_on: @until_on, now: @now)
    end

    # The day's slots within a week of this week's usual start; a free one another series holds in a
    # later week is that series'.
    def day_slots(date)
      result = super
      slots = result[:slots].filter_map do |slot|
        offset = self.class.offset_minutes(@lesson, Time.iso8601(slot[:starts_at]))
        next unless offset
        next slot unless slot[:state] == "free"

        holder = taken_weeks.held_by(offset)
        holder ? slot.merge(state: "series", learner_name: holder.learner.name) : slot.merge(offset: offset)
      end
      result.merge(slots: slots)
    end

    def slot(slot)
      offset = slot[:offset]
      result = super(slot.except(:offset))
      starts_at = Time.iso8601(slot[:starts_at]).in_time_zone
      taken = offset ? taken_weeks.for_offset(offset) : []
      result.merge(
        taken_weeks: taken.map do |date|
          { date: date.iso8601, line: RescheduleLines.taken_week(date.in_time_zone + series.start_minute.minutes + offset.minutes) }
        end,
        scope_line: (RescheduleLines.all_later(from_on, starts_at) if offset && @scope == "all_later")
      )
    end
  end
end
