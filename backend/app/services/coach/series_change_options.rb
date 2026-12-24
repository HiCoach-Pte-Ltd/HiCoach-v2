module Coach
  # The reschedule picker for changing a series from this lesson (spec, "Changing a series for a
  # period", decided 6 Dec 2026): "until" (to until_on, one of the series' next 26 usual dates, then
  # back to the usual time) or "all_later" (for good). The picker is RescheduleOptions' seven days,
  # with these differences:
  # - the series' own hold takes nothing (its weeks move too), and nor do its lessons that move with
  #   the change (Series::TakenWeeks#moving_lesson_ids: for all_later every later one still
  #   following the pattern, for until those inside the period); this lesson is `current` at its
  #   exact time, as in RescheduleOptions;
  # - the days are those within 6 days of this week's usual date (and from today to last_date): a
  #   change moves each week by less than a week (SeriesPeriod), so it never lands on another week.
  #   `from` outside them is invalid_date;
  # - refused (reschedule_waiting, named) while a series change waits on any lesson of the series;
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

    # The ones to show: not a week that is skipped, as no lesson is in it to end on. Ending on the week before moves the
    # same lessons.
    def self.until_offered(lesson)
      skipped = SeriesWeek.where(recurring_series_id: lesson.recurring_series_id, status: "skipped").pluck(:usual_starts_at)
      until_choices(lesson) - skipped.map { _1.in_time_zone.to_date }
    end

    # invalid_scope (not a series change, a one-off lesson, or a series that has ended); invalid_date (until_on missing for
    # until, or not one of the until choices). not_reschedulable first for a cancelled lesson: a page left open while
    # the weekly lesson was stopped reads that, not that this isn't a way to move it.
    def self.refuse_unless_series_change!(lesson, scope, until_on)
      refuse("invalid_scope") unless SCOPES.include?(scope)
      raise ::Requests::Refused.new("not_reschedulable", Copy.lesson_refusal("not_reschedulable", lesson)) if lesson.status == "cancelled"
      refuse("invalid_scope") unless lesson.recurring_series&.status == "active"
      refuse("invalid_date") if scope == "until" && !until_choices(lesson).include?(until_on)
    end

    # The offset of a new start from the week's usual start, in minutes; nil when it is a week or more.
    def self.offset_minutes(lesson, starts_at)
      minutes = ((starts_at - lesson.series_usual_starts_at) / 60).round
      minutes if minutes.abs <= SeriesPeriod::MAX_OFFSET_MINUTES
    end

    # Whether the picker offers this time as a free slot for the change.
    def self.offered?(coach_profile, lesson, starts_at, scope:, until_on:, now:, taken_weeks: nil, travel_minutes: 0, step_minutes: 60)
      new(coach_profile, lesson, scope: scope, until_on: until_on, taken_weeks: taken_weeks, now: now, travel_minutes: travel_minutes,
                                 step_minutes: step_minutes).slot_offered?(starts_at)
    end

    # taken_weeks: the change's Series::TakenWeeks, when the caller has read it already.
    def initialize(coach_profile, lesson, scope:, until_on: nil, from: nil, taken_weeks: nil, now: Time.current, travel_minutes: 0, step_minutes: 60)
      super(coach_profile, lesson, from: from, scope: scope, now: now, travel_minutes: travel_minutes, step_minutes: step_minutes)
      @until_on = @scope == "until" ? until_on : nil
      @taken_weeks = taken_weeks
    end

    # Whether the time is a free slot of this picker (the scope and until date already checked).
    def slot_offered?(starts_at)
      date = starts_at.in_time_zone.to_date
      return false unless (@first_date..@last_date).cover?(date)

      @diary = FreeSlots::Diary.new(@coach, from: date, to: date, except_series: ignore_series, except_lessons: ignore_lessons)
      iso = LessonCard.iso(starts_at)
      slots_on(date)[:slots].any? { _1[:starts_at] == iso && _1[:state] == "free" }
    end

    private

    def refuse_unless_offered!
      self.class.refuse_unless_series_change!(@lesson, @scope, @until_on)
      self.class.refuse_unless_reschedulable!(@lesson, @now)
      self.class.refuse_if_series_change_waiting!(@lesson, covering_only: false)
    end

    def series = @lesson.recurring_series
    def ignore_series = series
    def ignore_lessons = taken_weeks.moving_lesson_ids - [ @lesson.id ]
    def from_on = @lesson.series_usual_starts_at.in_time_zone.to_date
    def page_first_date = @lesson.recurring_series ? [ super, from_on - (DAYS - 1) ].max : super
    def page_last_date = @lesson.recurring_series ? [ super, from_on + (DAYS - 1) ].min : super

    # The page starts at `from` and stops at the last day shown (it can be shorter than seven days).
    def page_start = @from

    def scope_line
      @scope == "all_later" ? RescheduleLines::ALL_LATER : RescheduleLines.period(@lesson, @until_on)
    end

    def taken_weeks
      @taken_weeks ||= Series::TakenWeeks.new(series, from_lesson: @lesson, until_on: @until_on, now: @now)
    end

    # The day's slots within a week of this week's usual start; a free one another series holds in a
    # later week is that series', and one a weekly group class has in a later week is that class's.
    def day_slots(date)
      result = super
      slots = result[:slots].filter_map do |slot|
        offset = self.class.offset_minutes(@lesson, Time.iso8601(slot[:starts_at]))
        next unless offset
        next slot unless slot[:state] == "free"

        holder = taken_weeks.held_by(offset)
        next slot.merge(state: "series", learner_name: holder.learner.name) if holder

        class_series = taken_weeks.weekly_class_at(offset)
        class_series ? slot.merge(state: "lesson", learner_name: class_series.shown_title) : slot.merge(offset: offset)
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
        scope_line: (RescheduleLines.all_later(starts_at) if offset && @scope == "all_later")
      )
    end
  end
end
