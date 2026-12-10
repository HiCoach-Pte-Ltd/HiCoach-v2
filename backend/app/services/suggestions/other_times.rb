module Suggestions
  # Other times to offer someone who can't have the time they wanted (spec, "Suggesting another time",
  # decided 6 Dec 2026; plan, "Calls made"): first up to 3 free times on the wanted day, the picker's
  # on-the-hour slots nearest to the wanted start (the earlier on a tie); then the wanted clock time
  # on each other date allowed where it is free, the nearest date first (the earlier on a tie), up to
  # 6. Never the wanted time itself. What is free is Coach::FreeSlots' rule; one diary is read for all
  # the dates, so the answer costs a fixed number of queries. dates: the dates the caller allows (a
  # series change: the Monday-to-Sunday week of the taken week); the wanted day gets same-day times
  # only when it is one of them. Times are Singapore time.
  class OtherTimes
    SAME_DAY = 3
    SAME_TIME = 6

    Suggestion = Data.define(:starts_at, :ends_at, :kind)

    # ignore_lesson, ignore_series, ignore_lessons: as Coach::FreeSlots. diary: a Coach::FreeSlots::Diary
    # covering the dates, to share one with the caller (it then sets what takes nothing). travel_minutes: as
    # Coach::FreeSlots.
    def initialize(coach_profile, starts_at:, ends_at:, dates:, now:, ignore_lesson: nil, ignore_series: nil, ignore_lessons: [], diary: nil,
                   travel_minutes: 0)
      @coach = coach_profile
      @starts_at = starts_at.in_time_zone
      @ends_at = ends_at.in_time_zone
      @dates = dates.to_a.uniq.sort
      @now = now
      @ignore_lesson = ignore_lesson
      @ignore_series = ignore_series
      @ignore_lessons = ignore_lessons
      @diary = diary
      @travel_minutes = travel_minutes
      @wanted_date = @starts_at.to_date
    end

    # [Suggestion(starts_at, ends_at, kind: "same_day" | "same_time")], same-day times first.
    def call
      return [] if @dates.empty?

      @diary ||= Coach::FreeSlots::Diary.new(@coach, from: @dates.first, to: @dates.last, except_series: @ignore_series, except_lessons: @ignore_lessons)
      same_day + same_time
    end

    private

    def length = @ends_at - @starts_at

    def free_slots(date)
      Coach::FreeSlots.new(@coach, date: date, length_minutes: (length / 60).round, now: @now,
                                   ignore_lesson: @ignore_lesson, diary: @diary, travel_minutes: @travel_minutes)
    end

    def same_day
      return [] unless @dates.include?(@wanted_date)

      free_slots(@wanted_date).call[:slots]
        .select { _1[:state] == "free" }
        .map { Time.iso8601(_1[:starts_at]).in_time_zone }
        .reject { _1 == @starts_at }
        .sort_by { [ (_1 - @starts_at).abs, _1 ] }
        .first(SAME_DAY)
        .map { Suggestion.new(starts_at: _1, ends_at: _1 + length, kind: "same_day") }
    end

    def same_time
      clock = @starts_at - @wanted_date.in_time_zone
      (@dates - [ @wanted_date ])
        .sort_by { [ (_1 - @wanted_date).abs, _1 ] }
        .lazy
        .map { |date| [ date, date.in_time_zone + clock ] }
        .select { |date, starts_at| free_slots(date).free?(starts_at, starts_at + length) }
        .first(SAME_TIME)
        .map { |_, starts_at| Suggestion.new(starts_at: starts_at, ends_at: starts_at + length, kind: "same_time") }
    end
  end
end
