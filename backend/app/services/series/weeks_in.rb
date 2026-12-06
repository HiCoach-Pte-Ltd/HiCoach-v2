module Series
  # A series' weeks (Occurrences) limited to those whose usual date is in a range (an endless range
  # for every later week), answering what Series::Clash asks of Occurrences.
  class WeeksIn
    def initialize(occurrences, usual_dates)
      @occurrences = occurrences
      @usual_dates = usual_dates
    end

    def settled_on = @occurrences.settled_on

    def between(from_time, to_time)
      @occurrences.between(from_time, to_time).select { @usual_dates.cover?(_1.usual_starts_at.in_time_zone.to_date) }
    end

    def at(starts_at, ends_at)
      between(starts_at - 1.day, ends_at)
        .select { Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) }
        .min_by { _1.status == "skipped" ? 1 : 0 }
    end
  end
end
