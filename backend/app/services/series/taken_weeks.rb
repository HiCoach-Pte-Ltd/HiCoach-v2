module Series
  # The weeks a series change would land on a taken time (spec, "Changing a series for a period",
  # decided 6 Dec 2026; plan, "Calls made"). A change from one lesson shifts each later week it
  # covers by the same offset from the week's usual start (the latest period wins, so offsets never
  # add up). The weeks covered are the series' usual dates after this lesson's, to until_on, or for
  # "all later" up to the last thing in the coach's diary or the series' own created lessons, as
  # nothing later can take a week. Only weeks that still follow the pattern count: a week skipped or
  # moved on its own is left alone, and so is a week whose lesson is no longer open.
  #
  # A week is taken when a confirmed lesson or a lesson link, a group class that holds its time, a
  # holiday or Google Calendar busy time shares a minute with its new time. The series' own lessons that move with the change (this
  # lesson's and the covered weeks') take nothing; its others do (a week moved on its own), and so
  # does its first week after an until period, which stays where it is. Weeks are known by their
  # usual date.
  #
  # Another active series holding a week's new time beyond its created lessons is not a taken week:
  # that time is not offered at all (held_by). Nor is a time a weekly group class has in any week the
  # change covers (weekly_class_at; spec, "Weekly classes", 8 Dec 2026).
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
      @lesson = from_lesson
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

    # The ids of the series' lessons that move with the change: this lesson's and the covered weeks'.
    attr_reader :moving_lesson_ids

    # The open lesson of a covered week, or nil when it isn't made yet.
    def lesson_for(week) = @week_lessons[week.usual_starts_at]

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

    # The coach's weekly group class with a class at a covered week's new time, or nil. A change for
    # good is checked on past the weeks covered, to where every weekly class holds its time (or to
    # the series' own end date). The weekly classes are read on first use.
    def weekly_class_at(offset_minutes)
      return unless weekly_classes.any?

      starts = new_times(offset_minutes).map(&:last)
      if @until_on.nil?
        last_on = [ weekly_classes.check_until(@now.in_time_zone.to_date), @series.ends_on ].compact.min
        usual = (@weeks.last&.usual_starts_at || @usual) + 7.days
        while usual.in_time_zone.to_date <= last_on
          starts << usual + offset_minutes.minutes
          usual += 7.days
        end
      end
      weekly_classes.class_at_any(starts, @length)
    end

    # Whether anything that takes a week shares a minute with the time. For times inside the weeks
    # covered (and a week either side).
    def taken_at?(starts_at, ends_at)
      dates = starts_at.in_time_zone.to_date..ends_at.in_time_zone.to_date
      dates.any? { |date| @taken_on[date].any? { |from, to| Overlap.overlaps?(from, to, starts_at, ends_at) } } ||
        @holidays.any? { Overlap.overlaps?(_1.starts_on.in_time_zone, (_1.ends_on + 1).in_time_zone, starts_at, ends_at) } ||
        (@after && Overlap.overlaps?(@after.starts_at, @after.ends_at, starts_at, ends_at))
    end

    private

    def weekly_classes
      @weekly_classes ||= GroupClasses::WeeklyHolds.checker(@series.coach_profile)
    end

    # [[week, new start]] for the weeks whose new time has not started.
    def new_times(offset_minutes)
      @weeks.map { [ _1, _1.usual_starts_at + offset_minutes.minutes ] }.select { |_, starts_at| starts_at > @now }
    end

    def read_diary
      coach = @series.coach_profile
      first_on = @usual.to_date
      last_on = @until_on || all_later_last_on(coach, first_on)
      read_weeks(first_on, last_on)
      range_start = (first_on - 7).in_time_zone
      range_end = (last_on + 15).in_time_zone
      lessons = Lesson.where(coach_profile: coach, status: TAKING_STATUSES).where("starts_at < ? AND ends_at > ?", range_end, range_start)
                       .where.not(id: @moving_lesson_ids).pluck(:starts_at, :ends_at)
      classes = GroupClass.holding_time.where(coach_profile: coach).where("starts_at < ? AND ends_at > ?", range_end, range_start)
                           .pluck(:starts_at, :ends_at)
      @holidays = CoachHoliday.where(coach_profile: coach).where("starts_on <= ? AND ends_on >= ?", last_on + 15, first_on - 7).to_a
      busy = coach.user.calendar_connections.exists? ? coach.user.calendar_busy_blocks.where("starts_at < ? AND ends_at > ?", range_end, range_start) : CalendarBusyBlock.none
      @taken_on = by_date(lessons + classes + busy.pluck(:starts_at, :ends_at), first_on - 7, last_on + 15)
    end

    # { date => the times that touch it } for the dates read, so a week is checked against its own day and
    # not the whole diary.
    def by_date(times, first_on, last_on)
      times.each_with_object(Hash.new([].freeze)) do |(from, to), dates|
        ([ from.in_time_zone.to_date, first_on ].max..[ to.in_time_zone.to_date, last_on ].min).each { |date| dates[date] += [ [ from, to ] ] }
      end
    end

    # For all later: the last date anything in the diary takes, or the series' own lessons reach (so
    # every lesson made moves), a week on (a week's new time can be up to a week before its usual
    # date), or later still while another series' weeks still change.
    def all_later_last_on(coach, first_on)
      lesson_end = [ Lesson.where(coach_profile: coach, status: TAKING_STATUSES).maximum(:ends_at),
                     GroupClass.holding_time.where(coach_profile: coach).maximum(:ends_at) ].compact.max
      busy_end = coach.user.calendar_busy_blocks.maximum(:ends_at)
      own_last = @series.lessons.where(status: Lesson::OPEN_STATUSES).maximum(:series_usual_starts_at)
      dates = [ first_on, lesson_end, CoachHoliday.where(coach_profile: coach).maximum(:ends_on), busy_end, own_last,
                @series.lessons_created_until ].compact.map { _1.is_a?(Date) ? _1 : _1.in_time_zone.to_date }
      [ dates.max + 7, @holds.settled_on && @holds.settled_on + Clash::SETTLED_MARGIN_DAYS ].compact.max
    end

    # The usual weeks after this lesson's, to last_on, that follow the pattern (not skipped or moved
    # on their own) and whose lesson, if made, is still open; with an until date, also the week after
    # it, which keeps its time.
    def read_weeks(first_on, last_on)
      candidates = (first_on + 7).step(last_on, 7).filter_map { @occurrences.for_usual(_1.in_time_zone + @series.start_minute.minutes) }
      after = @until_on && @occurrences.for_usual((@until_on + 7).in_time_zone + @series.start_minute.minutes)
      lessons = @occurrences.lessons_for(candidates + [ after ].compact)
      open = ->(week) { (lesson = lessons[week.usual_starts_at]).nil? || Lesson::OPEN_STATUSES.include?(lesson.status) }

      @weeks = candidates.select { _1.status == "normal" && open.(_1) }
      @week_lessons = @weeks.to_h { [ _1.usual_starts_at, lessons[_1.usual_starts_at] ] }
      @moving_lesson_ids = [ @lesson.id ] + @week_lessons.values.compact.map(&:id)
      @after = after if after && after.status != "skipped" && open.(after)
    end
  end
end
