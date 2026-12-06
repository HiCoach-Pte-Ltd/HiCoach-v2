module Series
  # Time an active series holds beyond the weeks whose lessons exist: its weekly time in every
  # future week (spec, decided 6 Dec 2026). Up to lessons_created_until each week is its Lesson row,
  # so a week whose lesson was moved, cancelled or skipped is free there. During a period the series
  # holds only its shifted time, and its usual time is free; a moved week holds its own time; a
  # skipped week holds nothing.
  module Holds
    # The active series of the coach holding any minute of the time, or nil. except: a series (or its
    # id) to leave out.
    def self.holder(coach_profile, starts_at, ends_at, except: nil)
      series = RecurringSeries.where(coach_profile: coach_profile, status: "active")
      series = series.where.not(id: except) if except

      series.order(:created_at, :id).find do |s|
        held_from = s.lessons_created_until && (s.lessons_created_until + 1).in_time_zone
        Occurrences.new(s).between(starts_at - 1.day, ends_at).any? do |o|
          o.status != "skipped" && (held_from.nil? || o.starts_at >= held_from) &&
            Overlap.overlaps?(o.starts_at, o.ends_at, starts_at, ends_at)
        end
      end
    end
  end
end
