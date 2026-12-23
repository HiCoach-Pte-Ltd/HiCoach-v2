module Coach
  # The lessons and group classes a coach has given: a lesson that is over and wasn't cancelled, and a group
  # class that ran with a student in it (GroupClass.given), each without the time weather took.
  # ponytail: reads every one the coach has given, once; limit it by date if a coach ever has tens of
  # thousands.
  class TaughtTime
    Row = Data.define(:starts_at, :ends_at, :minutes)

    # 1080 -> "18", 1110 -> "18.5": minutes as hours, to one decimal.
    def self.hours(minutes) = (minutes / 60.0).round(1).to_s.delete_suffix(".0")

    def initialize(coach_profile, now:)
      @coach = coach_profile
      @now = now
    end

    def rows = @rows ||= (lessons + classes).sort_by(&:starts_at)

    # The Singapore date of the first one, or nil.
    def first_on = rows.first&.starts_at&.to_date

    def count(range) = within(range).size
    def minutes(range) = within(range).sum(&:minutes)

    private

    def within(range) = rows.select { range.cover?(_1.starts_at) }

    def lessons
      Lesson.where(coach_profile: @coach, status: %w[confirmed completed]).where(ends_at: ..@now).left_joins(:weather_report)
            .pluck(:starts_at, :ends_at, "weather_reports.unplayed_minutes")
            .map { |from, to, unplayed| row(from, to, unplayed.to_i) }
    end

    def classes
      @coach.group_classes.given.where(ends_at: ..@now).pluck(:starts_at, :ends_at, :weather_played_minutes)
            .map { |from, to, played| row(from, to, played ? length(from, to) - played : 0) }
    end

    def row(from, to, unplayed)
      Row.new(starts_at: from.in_time_zone, ends_at: to.in_time_zone, minutes: length(from, to) - unplayed)
    end

    def length(from, to) = ((to - from) / 60).round
  end
end
