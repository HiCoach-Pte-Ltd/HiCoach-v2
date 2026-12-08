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

    class Checker
      def initialize(series_list)
        @series = series_list
      end

      def holder(starts_at, ends_at)
        # A class is at most a few hours long, so one that overlaps the time starts on one of its
        # dates or the day before.
        dates = ((starts_at.in_time_zone.to_date - 1)..ends_at.in_time_zone.to_date).to_a
        @series.find do |series|
          dates.any? do |date|
            next false unless series.runs_on?(date) && (series.weeks_created_until.nil? || date > series.weeks_created_until)

            from = series.starts_at_on(date)
            Overlap.overlaps?(from, from + series.duration_minutes.minutes, starts_at, ends_at)
          end
        end
      end
    end
  end
end
