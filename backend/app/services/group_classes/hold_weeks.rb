module GroupClasses
  # A new weekly class takes its time every week (spec, "Weekly classes"): its first weeks are made
  # (ExtendWeekly), and every request waiting for one of their times is declined and a lesson link
  # there closes (Requests::DeclineCompeting), as when a lesson is confirmed. A weekly lesson request
  # that has room before the class stays: it stops the week before the class when the coach accepts it
  # (Series::Clash.stop_for_class). Run it inside the coach's lock.
  module HoldWeeks
    # The weeks made, soonest first, and the names of the people whose request was declined.
    def self.call(series, now:)
      coach = series.coach_profile
      weeks = ExtendWeekly.new(series, now: now).call
      keep = Coach::Requests.waiting_series(coach).includes(:series_periods, :series_weeks).select do |request|
        Series::Clash.stop_for_class(coach, Series::Occurrences.new(request), from: now)&.ends_on
      end
      declined = weeks.flat_map do |week|
        Requests::DeclineCompeting.call(coach, starts_at: week.starts_at, ends_at: week.ends_at, except: keep, now: now)
      end
      [ weeks, declined.uniq ]
    end
  end
end
