module Rain
  # What RefreshRainJob does every 5 minutes (spec, "Weather on the lesson card", 8 Dec 2026).
  # While no lesson or group class with a picked place is within 24 hours, nothing is asked.
  # Otherwise (a group class counts as a lesson in what follows):
  #
  # - NEA's forecasts are read again: the 2-hour one every 15 minutes, the 24-hour one every 30
  #   minutes (12 Dec 2026, as from 9 to 10 Dec).
  # - While a lesson starts within the next hour or so, NEA's newest rain readings are added to the
  #   ones kept. Readings older than 2 hours are dropped, except those from the hour before a
  #   lesson still under way, whose card keeps showing them.
  # - A lesson place whose position has been cleared (Google allows 30 days) gets it back from
  #   Google, so its card can find its area and its stations again.
  #
  # A source that can't be reached is left for the next run; what was kept stays.
  class Refresh
    # How often RefreshRainJob runs (config/recurring.yml).
    EVERY = 5.minutes
    TWO_HOUR_EVERY = 15.minutes
    DAY_EVERY = 30.minutes
    # The rain check starts 1 hour before a lesson; readings are kept from one run before that.
    READINGS_AHEAD = CHECK_AHEAD + 5.minutes
    KEEP_READINGS = 2.hours
    # Google is asked for at most this many positions in one run.
    MOST_PLACES = 50

    # Whether a lesson starts within the next hour or so, so the rain readings are kept up to date
    # (Rain::Cards checks the same to tell whether the job has fallen behind).
    def self.readings_due?(lessons, now)
      lessons.any? { _1.starts_at > now && _1.starts_at <= now + READINGS_AHEAD }
    end

    def initialize(now: Time.current)
      @now = now
    end

    def call
      return unless Rain.on?

      # Lessons and group classes alike: what follows only reads their times and places.
      lessons = [ Lesson.where(status: STATUSES), GroupClass.where(status: CLASS_STATUS) ].flat_map do |events|
        events.where.not(place_id: nil).where("starts_at <= ? AND ends_at > ?", @now + FORECAST_AHEAD, @now).to_a
      end.sort_by(&:starts_at)
      return if lessons.empty?

      keep(WeatherFeed::TWO_HOUR, TWO_HOUR_EVERY) { Rain.nea.two_hour }
      keep(WeatherFeed::DAY, DAY_EVERY) { Rain.nea.twenty_four_hour }
      readings(lessons)
      positions(lessons.map(&:place_id).uniq)
    end

    private

    def keep(name, every)
      feed = WeatherFeed.find_or_initialize_by(name: name)
      return if feed.persisted? && feed.fetched_at > @now - every

      feed.update!(payload: yield, fetched_at: @now)
    rescue Unavailable => e
      Rails.logger.warn("Rain: #{name} not refreshed: #{e.message}")
    end

    def readings(lessons)
      return unless self.class.readings_due?(lessons, @now)

      # lessons are in start order, and the ones under way are among them.
      keep_from = [ @now - KEEP_READINGS, lessons.first.starts_at - CHECK_AHEAD ].min
      feed = WeatherFeed.find_or_initialize_by(name: WeatherFeed::RAIN)
      kept = merge(feed.payload, Rain.nea.rainfall(date: @now.in_time_zone.to_date))
      kept["readings"] = kept["readings"].select { time(_1["at"]) > keep_from }.sort_by { time(_1["at"]) }
      feed.update!(payload: kept, fetched_at: @now)
    rescue Unavailable => e
      Rails.logger.warn("Rain: rain readings not refreshed: #{e.message}")
    end

    # One reading for each time, as it was last read: the newest one gets more stations each time. A
    # station keeps the position it was last given.
    def merge(kept, read)
      readings = Array(read["readings"]) + Array(kept["readings"])
      { "stations" => (kept["stations"] || {}).merge(read["stations"] || {}), "readings" => readings.uniq { time(_1["at"]) } }
    end

    def time(text) = Time.zone.iso8601(text)

    def positions(place_ids)
      return unless Places.on?

      Place.where(id: place_ids).reject { _1.position?(@now) }.first(MOST_PLACES).each do |place|
        Places.refresh(place, now: @now)
      rescue Places::NotFound
        next
      end
    rescue Places::Unavailable => e
      # The other places wait for the next run, so Google isn't asked 50 times while it is down.
      Rails.logger.warn("Rain: place positions not refreshed: #{e.message}")
    end
  end
end
