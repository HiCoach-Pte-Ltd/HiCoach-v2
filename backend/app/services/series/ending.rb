module Series
  # What a weekly lesson with an end date (RecurringSeries#ends_on) comes to, for the lines that say
  # so (spec, "Weekly classes", 8 Dec 2026: the student and the coach see the dates it runs between
  # and how many lessons that is, and that it stops because the coach has a weekly class then).
  module Ending
    # first_at, last_at: the starts of its first and last lessons from `from` on. lessons: how many
    # there are. class_series, class_from: the weekly class that has its time the week after it
    # ends, and that week's start; both nil when no class is there any more.
    Summary = Data.define(:first_at, :last_at, :lessons, :class_series, :class_from)

    # nil for a series with no end date, or with no lesson left from `from` on. Weeks already
    # skipped, and weeks in one of the coach's holidays (which will be skipped when they are made),
    # aren't lessons.
    def self.summary(series, from:)
      return unless series.ends_on

      weeks = Occurrences.new(series).between(from, (series.ends_on + 15).in_time_zone).reject { _1.status == "skipped" }
      weeks = without_holidays(series, weeks)
      return if weeks.empty?

      class_from = (series.ends_on + 7).in_time_zone + series.start_minute.minutes
      class_series = GroupClasses::WeeklyHolds.checker(series.coach_profile)
                                              .class_at(class_from, class_from + series.duration_minutes.minutes)
      Summary.new(first_at: weeks.first.starts_at, last_at: weeks.last.starts_at, lessons: weeks.size,
                  class_series: class_series, class_from: (class_from if class_series))
    end

    def self.without_holidays(series, weeks)
      return weeks if weeks.empty?

      holidays = CoachHoliday.where(coach_profile_id: series.coach_profile_id)
                             .where("starts_on <= ? AND ends_on >= ?", weeks.last.ends_at.in_time_zone.to_date, weeks.first.starts_at.in_time_zone.to_date).to_a
      weeks.reject { |week| holidays.any? { Overlap.overlaps?(_1.starts_on.in_time_zone, (_1.ends_on + 1).in_time_zone, week.starts_at, week.ends_at) } }
    end

    private_class_method :without_holidays
  end
end
