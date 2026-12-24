module Series
  # When a series' weeks and another time want the same minutes (Overlap): a skipped week wants
  # nothing. Two series are compared week by week until both have settled into their weekly pattern
  # (Occurrences#settled_on), so they compete if any week ever meets, not only the first.
  module Clash
    # Weeks checked past the later settled date: one whole week, with room for a shift of up to 7 days.
    SETTLED_MARGIN_DAYS = 21

    # The series' week (not skipped) sharing a minute with the time, or nil.
    def self.week_at(occurrences, starts_at, ends_at)
      occurrence = occurrences.at(starts_at, ends_at)
      occurrence if occurrence && occurrence.status != "skipped"
    end

    # What one of the coach's weekly group classes does to something weekly set at its time (spec,
    # "Weekly classes", 8 Dec 2026). Nothing else weekly can share a weekly class's time. When the
    # class's first date is still ahead, a weekly lesson (or a second weekly class) can run in the
    # weeks before it and stops there: weeks_before is how many of its weeks come before the first
    # one the class has. It needs at least MIN_WEEKS_BEFORE of them (Recommended: one lesson isn't
    # weekly); with fewer, or when the class has started by its first week, weeks_before is 0 and it
    # can't be set at all.
    ClassAhead = Data.define(:class_series, :weeks_before) do
      def room? = weeks_before.positive?
    end

    MIN_WEEKS_BEFORE = 2

    # starts: the weekly starts that would happen (each `length` long), earliest first. checker: the
    # coach's weekly classes (GroupClasses::WeeklyHolds.checker). nil when no class is met.
    def self.class_ahead(checker, starts, length)
      class_series, index = checker.first_class_at(starts, length)
      return unless class_series

      room = index >= MIN_WEEKS_BEFORE && class_series.starts_on > starts.first.in_time_zone.to_date
      ClassAhead.new(class_series: class_series, weeks_before: room ? index : 0)
    end

    # Where a series stops for a weekly class: ends_on is the usual date of its last week before the
    # class, or nil when it can't be set at all (ClassAhead#room?).
    Stop = Data.define(:class_series, :ends_on)

    # The Stop a weekly class gives the series' weeks from `from` on (the ones that still happen), or
    # nil when it meets none. Checked far enough to meet a class that hasn't started yet. checker: as class_ahead's.
    def self.stop_for_class(coach_profile, occurrences, from:, checker: GroupClasses::WeeklyHolds.checker(coach_profile))
      return unless checker.any?

      last = checker.check_until([ occurrences.settled_on, from.in_time_zone.to_date ].max)
      weeks = occurrences.between(from, (last + 1).in_time_zone).reject { _1.status == "skipped" }
      return if weeks.empty?

      # Each week is looked up with its own times: a moved week needn't be the usual length.
      index = weeks.index { checker.class_at(_1.starts_at, _1.ends_at) }
      return unless index

      class_series = checker.class_at(weeks[index].starts_at, weeks[index].ends_at)
      room = index >= MIN_WEEKS_BEFORE && class_series.starts_on > weeks.first.starts_at.in_time_zone.to_date
      Stop.new(class_series: class_series, ends_on: (weeks[index - 1].usual_starts_at.in_time_zone.to_date if room))
    end

    # The first week of b that shares a minute with a week of a starting at or after from (neither
    # skipped), or nil when they never meet.
    def self.first_shared_week(a, b, from:)
      last = [ a.settled_on, b.settled_on, from.in_time_zone.to_date ].max + SETTLED_MARGIN_DAYS
      a.between(from, last.in_time_zone).each do |week|
        next if week.status == "skipped"

        shared = week_at(b, week.starts_at, week.ends_at)
        return shared if shared
      end
      nil
    end
  end
end
