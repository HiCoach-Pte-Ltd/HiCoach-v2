module Admin
  # How long someone took to answer, as the admin panel counts it (Joshua, 9 Dec 2026): the hours
  # from 10 pm to 10 am Singapore time don't count, as for a coach's reply time in chat, but an answer
  # given during those hours counts the night time up to it. A request at 11 pm answered at 10:30 am
  # took 30 minutes; one at 11 pm answered at 11:20 pm took 20 minutes; one at 9:30 pm answered at
  # 11 pm took 1 h 30 min.
  module ResponseClock
    ZONE = "Asia/Singapore".freeze
    DAY_STARTS = 10
    DAY_ENDS = 22

    # Seconds, as above; 0 when to isn't after from.
    def self.seconds(from, to)
      zone = Time.find_zone(ZONE)
      from = from.in_time_zone(zone)
      to = to.in_time_zone(zone)
      return 0 if to <= from

      day_seconds(zone, from, to) + night_seconds(zone, from, to)
    end

    # "45 min", "3 h 10 min", "1 min" for less than a minute.
    def self.words(seconds)
      minutes = [ (seconds / 60.0).round, 1 ].max
      hours, minutes = minutes.divmod(60)
      [ ("#{hours} h" if hours.positive?), ("#{minutes} min" if minutes.positive? || hours.zero?) ].compact.join(" ")
    end

    def self.day_seconds(zone, from, to)
      (from.to_date..to.to_date).sum do |day|
        starts = zone.local(day.year, day.month, day.day, DAY_STARTS)
        ends = zone.local(day.year, day.month, day.day, DAY_ENDS)
        [ [ ends, to ].min - [ starts, from ].max, 0 ].max
      end
    end

    # The night the answer came in, from its start (or the request, if later) to the answer.
    def self.night_seconds(zone, from, to)
      return 0 if (DAY_STARTS...DAY_ENDS).cover?(to.hour)

      night_day = to.hour >= DAY_ENDS ? to.to_date : to.to_date - 1
      night_starts = zone.local(night_day.year, night_day.month, night_day.day, DAY_ENDS)
      to - [ night_starts, from ].max
    end
    private_class_method :day_seconds, :night_seconds
  end
end
