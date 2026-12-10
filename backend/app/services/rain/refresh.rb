module Rain
  # What RefreshRainJob does every 5 minutes (spec, "Weather on the lesson card", 8 Dec 2026).
  # While no lesson or group class with a picked place is within 24 hours, nothing is asked.
  # Otherwise (a group class counts as a lesson in what follows):
  #
  # - While a lesson starts within the next hour or so, NEA's newest rain reading is added to the
  #   ones kept. With less than most of the last hour kept (the first run for a while), the day's
  #   readings so far are read once to fill it in. Readings older than 2 hours are dropped, except
  #   those from the hour before a lesson still under way, whose card keeps showing them.
  # - OpenWeather is asked for each lesson place's chance of rain, again every 3 hours. A place
  #   whose position has been cleared (Google allows 30 days) gets it back from Google first.
  #
  # A source that can't be reached is left for the next run; what was kept stays.
  class Refresh
    # How often RefreshRainJob runs (config/recurring.yml).
    EVERY = 5.minutes
    FORECAST_EVERY = 3.hours
    # The rain check starts 1 hour before a lesson; readings are kept from one run before that.
    READINGS_AHEAD = CHECK_AHEAD + 5.minutes
    KEEP_READINGS = 2.hours
    # NEA gives 12 readings an hour. Fewer than this many from the last hour: the day is read.
    ENOUGH_READINGS = 10
    # OpenWeather's free plan allows 60 requests a minute.
    MOST_PLACES = 50
    DROP_FORECASTS_AFTER = 2.days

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

      readings(lessons)
      forecasts(lessons.map(&:place_id).uniq)
    end

    private

    def readings(lessons)
      return unless Rain.nea && self.class.readings_due?(lessons, @now)

      # lessons are in start order, and the ones under way are among them.
      keep_from = [ @now - KEEP_READINGS, lessons.first.starts_at - CHECK_AHEAD ].min
      feed = WeatherFeed.find_or_initialize_by(name: WeatherFeed::RAIN)
      kept = merge(feed.payload, Rain.nea.rainfall)
      kept = merge(kept, Rain.nea.rainfall(date: @now.in_time_zone.to_date)) if thin?(kept)
      kept["readings"] = kept["readings"].select { time(_1["at"]) > keep_from }.sort_by { time(_1["at"]) }
      feed.update!(payload: kept, fetched_at: @now)
    rescue Unavailable => e
      Rails.logger.warn("Rain: rain readings not refreshed: #{e.message}")
    end

    # One reading for each time; a station keeps the position it was last given.
    def merge(kept, read)
      readings = Array(kept["readings"]) + Array(read["readings"])
      { "stations" => (kept["stations"] || {}).merge(read["stations"] || {}), "readings" => readings.uniq { time(_1["at"]) } }
    end

    def thin?(kept)
      kept["readings"].count { time(_1["at"]) > @now - CHECK_AHEAD } < ENOUGH_READINGS
    end

    def time(text) = Time.zone.iso8601(text)

    def forecasts(place_ids)
      return unless Rain.forecaster

      kept = RainForecast.where(place_id: place_ids).index_by(&:place_id)
      due = place_ids.reject { kept[_1] && kept[_1].fetched_at > @now - FORECAST_EVERY }.first(MOST_PLACES)
      places = Place.where(id: due).index_by(&:id)
      due.each { forecast(places[_1], kept[_1]) }
      RainForecast.where(fetched_at: ..(@now - DROP_FORECASTS_AFTER)).delete_all
    rescue Unavailable => e
      # The other places wait for the next run, so a source that is down isn't asked 50 times.
      Rails.logger.warn("Rain: chance of rain not refreshed: #{e.message}")
    end

    def forecast(place, kept)
      place = positioned(place)
      return unless place

      blocks = Rain.forecaster.forecast(place.latitude, place.longitude)
      (kept || RainForecast.new(place: place))
        .update!(blocks: blocks.map { { "at" => _1.at.iso8601, "chance" => _1.chance } }, fetched_at: @now)
    end

    # The place with a position, or nil when it has none and Google can't give it back now.
    def positioned(place)
      return place if place.position?(@now)
      return nil unless Places.on?

      Places.refresh(place, now: @now)
    rescue Places::Unavailable, Places::NotFound
      nil
    end
  end
end
