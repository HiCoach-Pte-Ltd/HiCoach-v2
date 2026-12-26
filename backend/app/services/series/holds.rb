module Series
  # Time an active series holds beyond the weeks whose lessons exist: its weekly time in every
  # future week (spec, decided 6 Dec 2026). Up to lessons_created_until each week is its Lesson row,
  # so a week whose lesson was moved, cancelled or skipped is free there; any week that has a lesson
  # is free whatever lessons_created_until says, and with none set nothing is created yet. During a
  # period the series holds only its shifted time, and its usual time is free; a moved week holds
  # its own time; a skipped week holds nothing.
  module Holds
    # The active series of the coach holding any minute of the time, or nil. except: a series (or its
    # id) to leave out.
    def self.holder(coach_profile, starts_at, ends_at, except: nil)
      active(coach_profile, except).find do |s|
        occurrences = Occurrences.new(s)
        overlapping = held_weeks(s, occurrences, starts_at, ends_at)
        with_lessons = occurrences.lessons_for(overlapping)
        overlapping.any? { !with_lessons.key?(_1.usual_starts_at) }
      end
    end

    # The same check for many times at once: the coach's active series, their weeks and the weeks
    # that have lessons are read once (a fixed number of queries), then each time is checked in memory.
    # The holder's learner is read with them, so naming it costs nothing more.
    #   checker = Series::Holds.checker(coach, except: series); checker.holder(starts_at, ends_at)
    def self.checker(coach_profile, except: nil)
      Checker.new(active(coach_profile, except).includes(:series_periods, :series_weeks, :learner).to_a)
    end

    class Checker
      def initialize(series_list)
        @series = series_list.map { [ _1, Occurrences.new(_1) ] }
      end

      # The latest date any of the series changes its weekly pattern or has lessons created to, or nil.
      def settled_on
        @series.flat_map { |s, occurrences| [ occurrences.settled_on, s.lessons_created_until ] }.compact.max
      end

      def holder(starts_at, ends_at) = held(starts_at, ends_at)&.first

      # The first [series, its week] that holds any minute of the time, or nil.
      def held(starts_at, ends_at)
        @series.each do |s, occurrences|
          week = Holds.held_weeks(s, occurrences, starts_at, ends_at).find { !made.include?([ s.id, _1.usual_starts_at ]) }
          return [ s, week ] if week
        end
        nil
      end

      # [series, starts_at, ends_at] of every week held that shares a minute with the time, the oldest series first.
      # Asked once for a long time, so it reads only the lessons from the first of the weeks on, most often none.
      def holds(starts_at, ends_at)
        weeks = @series.flat_map { |s, occurrences| Holds.held_weeks(s, occurrences, starts_at, ends_at).map { [ s, _1 ] } }
        from = weeks.map { _2.usual_starts_at }.min || ends_at
        with_lessons = lessons_made.where(series_usual_starts_at: from..).pluck(:recurring_series_id, :series_usual_starts_at).to_set
        weeks.reject { |s, week| with_lessons.include?([ s.id, week.usual_starts_at ]) }.map { |s, week| [ s, week.starts_at, week.ends_at ] }
      end

      private

      # [series id, usual start] of every week that has a lesson, read once for all the times holder is asked about.
      def made = @made ||= lessons_made.where.not(series_usual_starts_at: nil).pluck(:recurring_series_id, :series_usual_starts_at).to_set
      def lessons_made = Lesson.where(recurring_series_id: @series.map { _1.first.id })
    end

    def self.active(coach_profile, except)
      series = RecurringSeries.where(coach_profile: coach_profile, status: "active")
      series = series.where.not(id: except) if except
      series.order(:created_at, :id)
    end

    # The series' weeks, not skipped and from the day after lessons_created_until, sharing a minute with the time.
    def self.held_weeks(series, occurrences, starts_at, ends_at)
      held_from = series.lessons_created_until && (series.lessons_created_until + 1).in_time_zone
      return [] if held_from && held_from >= ends_at

      occurrences.between(starts_at - 1.day, ends_at).select do |o|
        o.status != "skipped" && (held_from.nil? || o.starts_at >= held_from) &&
          Overlap.overlaps?(o.starts_at, o.ends_at, starts_at, ends_at)
      end
    end

    private_class_method :active
  end
end
