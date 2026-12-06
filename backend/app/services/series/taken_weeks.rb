module Series
  # The weeks a series change would land on a taken time (spec, "Changing a series for a period",
  # decided 6 Dec 2026; plan, "Calls made"). A change from one lesson shifts each later week it
  # covers by the same offset from the week's usual start (the latest period wins, so offsets never
  # add up). The weeks covered are the series' usual dates after this lesson's, to until_on, or for
  # "all later" up to the last thing in the coach's diary (confirmed lessons, lesson links, holidays,
  # busy blocks), as nothing later can take a week. Only weeks that still follow the pattern count: a
  # week skipped or moved on its own is left alone, and so is a week whose lesson is no longer open.
  # A week is taken when a confirmed lesson or a lesson link (not this series' own), a holiday or
  # Google Calendar busy time shares a minute with its new time. Weeks are known by their usual date.
  #
  # Another active series holding a week's new time beyond its created lessons is not a taken week:
  # that time is not offered at all (held_by).
  #
  # Everything is read once, with a fixed number of queries; each offset is then checked in memory:
  #   weeks = Series::TakenWeeks.new(series, from_lesson:, until_on:, now:); weeks.for_offset(1320)
  class TakenWeeks
    TAKING_STATUSES = %w[confirmed waiting_for_student].freeze

    def self.call(series, from_lesson:, offset_minutes:, until_on:, now:)
      new(series, from_lesson: from_lesson, until_on: until_on, now: now).for_offset(offset_minutes)
    end

    def initialize(series, from_lesson:, until_on:, now:)
      @series = series
      @usual = from_lesson.series_usual_starts_at.in_time_zone
      @until_on = until_on
      @now = now
      @length = series.duration_minutes.minutes
      @occurrences = Occurrences.new(series)
      @holds = Holds.checker(series.coach_profile, except: series)
      read_diary
    end

    # The weeks the change covers that still follow the pattern, earliest first.
    attr_reader :weeks

    # The usual dates of the weeks whose new time is taken, earliest first.
    def for_offset(offset_minutes)
      new_times(offset_minutes).select { |_, starts_at| taken_at?(starts_at, starts_at + @length) }
                               .map { |week, _| week.usual_starts_at.to_date }
    end

    # The first other active series holding a week's new time, or nil.
    def held_by(offset_minutes)
      new_times(offset_minutes).each do |_, starts_at|
        holder = @holds.holder(starts_at, starts_at + @length)
        return holder if holder
      end
      nil
    end

    # Whether a confirmed lesson or a lesson link (not this series' own), a holiday or busy time
    # shares a minute with the time. For times inside the weeks covered (and a week either side).
    def taken_at?(starts_at, ends_at)
      @lessons.any? { Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) } ||
        @holidays.any? { Overlap.overlaps?(_1.starts_on.in_time_zone, (_1.ends_on + 1).in_time_zone, starts_at, ends_at) } ||
        @busy.any? { Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) }
    end

    private

    # [[week, new start]] for the weeks whose new time has not started.
    def new_times(offset_minutes)
      @weeks.map { [ _1, _1.usual_starts_at + offset_minutes.minutes ] }.select { |_, starts_at| starts_at > @now }
    end

    def read_diary
      coach = @series.coach_profile
      first_on = @usual.to_date
      last_on = @until_on || all_later_last_on(coach, first_on)
      range_start = (first_on - 7).in_time_zone
      range_end = (last_on + 8).in_time_zone
      @lessons = Lesson.where(coach_profile: coach, status: TAKING_STATUSES).where("starts_at < ? AND ends_at > ?", range_end, range_start)
                       .where("recurring_series_id IS NULL OR recurring_series_id <> ?", @series.id).to_a
      @holidays = CoachHoliday.where(coach_profile: coach).where("starts_on <= ? AND ends_on >= ?", last_on + 8, first_on - 7).to_a
      @busy = coach.user.calendar_connections.exists? ? coach.user.calendar_busy_blocks.where("starts_at < ? AND ends_at > ?", range_end, range_start).to_a : []
      @weeks = following_weeks(first_on, last_on)
    end

    # For all later: the last date anything in the diary takes, a week on (a week's new time can be
    # up to a week before its usual date), or later still while another series' weeks still change.
    def all_later_last_on(coach, first_on)
      lesson_end = Lesson.where(coach_profile: coach, status: TAKING_STATUSES).where("recurring_series_id IS NULL OR recurring_series_id <> ?", @series.id)
                         .maximum(:ends_at)
      busy_end = coach.user.calendar_busy_blocks.maximum(:ends_at)
      dates = [ first_on, lesson_end&.in_time_zone&.to_date, CoachHoliday.where(coach_profile: coach).maximum(:ends_on),
                busy_end&.in_time_zone&.to_date ].compact
      [ dates.max + 7, @holds.settled_on && @holds.settled_on + Clash::SETTLED_MARGIN_DAYS ].compact.max
    end

    # The usual weeks after this lesson's, to last_on, that follow the pattern (not skipped or moved
    # on their own) and whose lesson, if made, is still open.
    def following_weeks(first_on, last_on)
      weeks = (first_on + 7).step(last_on, 7).filter_map { @occurrences.for_usual(_1.in_time_zone + @series.start_minute.minutes) }
                            .select { _1.status == "normal" }
      lessons = @occurrences.lessons_for(weeks)
      weeks.select { (lesson = lessons[_1.usual_starts_at]).nil? || Lesson::OPEN_STATUSES.include?(lesson.status) }
    end
  end
end
