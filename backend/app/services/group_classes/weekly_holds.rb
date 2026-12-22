module GroupClasses
  # Time a weekly class holds in the weeks whose classes aren't made yet (spec, "Weekly classes",
  # 8 Dec 2026: the time is blocked every week from the day the class is made, even with nobody in
  # it). Up to weeks_created_until each week is its GroupClass row (a week that was skipped or
  # cancelled is free there); after it, the class holds its weekly time on every date it runs.
  module WeeklyHolds
    # The coach's active weekly class holding any minute of the time, or nil. except: a weekly class
    # (or its id) to leave out.
    def self.holder(coach_profile, starts_at, ends_at, except: nil)
      checker(coach_profile, except: except).holder(starts_at, ends_at)
    end

    # The same check for many times: the weekly classes are read once, then each time is checked in
    # memory.
    def self.checker(coach_profile, except: nil)
      series = GroupClassSeries.where(coach_profile: coach_profile, status: "active")
      series = series.where.not(id: except.try(:id) || except) if except
      Checker.new(series.includes(:sport).order(:created_at, :id).to_a)
    end

    # Days past today (or a class's first date) by which every weekly class has reached a week not
    # made yet, whose time it holds whatever happened to the weeks made (4 weeks ahead).
    CHECK_DAYS = 35

    class Checker
      def initialize(series_list)
        @series = series_list
      end

      def any? = @series.any?

      # The date to check weekly times up to, from that date: far enough to meet every weekly class
      # if they ever meet, the ones that haven't started too.
      def check_until(from_date)
        ([ from_date ] + @series.map(&:starts_on)).max + CHECK_DAYS
      end

      # The weekly class that has a class at the time: a week made and still open, or its hold on a
      # week not made yet. A week that was skipped or cancelled has none. Nothing else weekly can
      # share such a time (spec, "Weekly classes", 8 Dec 2026).
      def class_at(starts_at, ends_at)
        made = made_weeks.find { |_, from, to| Overlap.overlaps?(from, to, starts_at, ends_at) }
        made ? @series.find { _1.id == made.first } : holder(starts_at, ends_at)
      end

      # The first of these weekly times (each a start, `length` long) a weekly class has, or nil.
      def class_at_any(starts, length)
        first_class_at(starts, length)&.first
      end

      # The same, with where it is: [the weekly class, the index of the first start it has], or nil.
      def first_class_at(starts, length)
        starts.each_with_index do |starts_at, index|
          found = class_at(starts_at, starts_at + length)
          return [ found, index ] if found
        end
        nil
      end

      def holder(starts_at, ends_at) = @series.find { held(_1, starts_at, ends_at).any? }

      # [weekly class, starts_at, ends_at] of every hold on a week not made yet that shares a minute with the
      # time, the oldest weekly class first.
      def holds(starts_at, ends_at)
        @series.flat_map { |series| held(series, starts_at, ends_at).map { [ series, *_1 ] } }
      end

      private

      def held(series, starts_at, ends_at)
        # A class is at most a few hours long, so one that overlaps the time starts on one of its
        # dates or the day before.
        ((starts_at.in_time_zone.to_date - 1)..ends_at.in_time_zone.to_date).filter_map do |date|
          next unless series.runs_on?(date) && (series.weeks_created_until.nil? || date > series.weeks_created_until)

          from = series.starts_at_on(date)
          to = from + series.duration_minutes.minutes
          [ from, to ] if Overlap.overlaps?(from, to, starts_at, ends_at)
        end
      end

      # [series id, starts_at, ends_at] of the open weeks made, read once.
      def made_weeks
        @made_weeks ||=
          if @series.empty?
            []
          else
            GroupClass.where(group_class_series_id: @series.map(&:id), status: "open").pluck(:group_class_series_id, :starts_at, :ends_at)
          end
      end
    end
  end
end
