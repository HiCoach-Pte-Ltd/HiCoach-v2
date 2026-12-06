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
