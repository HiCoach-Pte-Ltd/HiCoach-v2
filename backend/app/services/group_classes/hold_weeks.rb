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

    # The names of the people whose request a weekly class not made yet would decline, for the form to
    # say first. starts: its first weeks that are free; those past the 4 weeks made at once don't count
    # yet, except the first (ExtendWeekly). A weekly request with room before the class stays, as in call.
    # shortcut: a request offering several times is left out, since it is only declined when none of
    # them is left; count it when coaches are surprised by one.
    def self.asking(coach, starts, length, now:)
      made_until = now.in_time_zone.to_date + ExtendWeekly::AHEAD_DAYS
      starts = starts.select { _1 == starts.first || _1.in_time_zone.to_date < made_until }
      return [] if starts.empty?

      meets = ->(from, to) { starts.any? { Overlap.overlaps?(_1, _1 + length, from, to) } }
      bookings = Coach::Requests.waiting_bookings(coach).where.not(id: BookingTime.select(:lesson_id)).includes(:payer)
                                .select { meets.(_1.starts_at, _1.ends_at) }
      weekly = Coach::Requests.waiting_series(coach).includes(:payer, :series_periods, :series_weeks).select do |series|
        weeks = Series::Occurrences.new(series)
        starts.any? { Series::Clash.week_at(weeks, _1, _1 + length) } &&
          weeks.between(now, starts.first).count { _1.status != "skipped" } < Series::Clash::MIN_WEEKS_BEFORE
      end
      moves = Coach::Requests.waiting_reschedules(coach).includes(:reschedule_request_times, lesson: :payer)
                             .select { |move| !move.several_times? && move.times.any? { meets.(_1.starts_at, _1.ends_at) } }
      [ *bookings, *weekly, *moves.map(&:lesson) ].map { _1.payer.name }.uniq
    end
  end
end
