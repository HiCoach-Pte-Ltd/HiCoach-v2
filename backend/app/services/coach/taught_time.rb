module Coach
  # The lessons and group classes a coach has given: a lesson that is over and wasn't cancelled, and a group
  # class that ran with a student in it (GroupClass.given), each without the time weather took.
  # ponytail: reads every one the coach has given, once; limit it by date if a coach ever has tens of
  # thousands.
  class TaughtTime
    Row = Data.define(:starts_at, :ends_at, :minutes)

    # 1080 -> "18", 1110 -> "18.5": minutes as hours, to one decimal.
    def self.hours(minutes) = (minutes / 60.0).round(1).to_fs(:delimited).delete_suffix(".0")

    # How many each of these coaches has given: coach profile id => count. A coach with none isn't in it.
    def self.counts(coaches, now:)
      [ lessons(coaches, now), classes(coaches, now) ].map { _1.group(:coach_profile_id).count }.reduce { |a, b| a.merge(b) { |_, x, y| x + y } }
    end

    def self.lessons(coach, now) = Lesson.where(coach_profile: coach, status: %w[confirmed completed], ends_at: ..now)
    def self.classes(coach, now) = GroupClass.given.where(coach_profile: coach, ends_at: ..now)

    def initialize(coach_profile, now:)
      @coach = coach_profile
      @now = now
    end

    def rows = @rows ||= rows_of(lessons, classes)

    # Those that started on that Singapore date or later: a coach with years of lessons has few of them.
    def since(date) = rows_of(lessons.where(starts_at: date.in_time_zone..), classes.where(starts_at: date.in_time_zone..))

    # The Singapore date of the first one, or nil.
    def first_on
      return @first_on if defined?(@first_on)

      @first_on = [ lessons, classes ].filter_map { _1.minimum(:starts_at) }.min&.in_time_zone&.to_date
    end

    def count(range) = within(range).size
    def minutes(range) = within(range).sum(&:minutes)

    private

    # Goes through the range's own rows only (they are in order): the average month asks for each of 12 months.
    def within(range)
      first = range.begin ? rows.bsearch_index { _1.starts_at >= range.begin } || rows.size : 0
      rows.drop(first).take_while { range.cover?(_1.starts_at) }
    end

    def lessons = self.class.lessons(@coach, @now)
    def classes = self.class.classes(@coach, @now)

    def rows_of(lessons, classes)
      given = lessons.left_joins(:weather_report).pluck(:starts_at, :ends_at, "weather_reports.unplayed_minutes")
                     .map { |from, to, unplayed| row(from, to, unplayed.to_i) }
      ran = classes.pluck(:starts_at, :ends_at, :weather_played_minutes)
                   .map { |from, to, played| row(from, to, played ? length(from, to) - played : 0) }
      (given + ran).sort_by(&:starts_at)
    end

    def row(from, to, unplayed)
      Row.new(starts_at: from.in_time_zone, ends_at: to.in_time_zone, minutes: length(from, to) - unplayed)
    end

    def length(from, to) = ((to - from) / 60).round
  end
end
