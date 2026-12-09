module Rain
  # What the coach's lesson cards say about rain (spec, "Weather on the lesson card", 8 Dec 2026),
  # for a list of lessons, read only from what RefreshRainJob has kept:
  #
  #   { lesson.id => { chance:, words:, sky:, line:, check: } }
  #
  # - chance: OpenWeather's chance of rain for the lesson's time, 0 to 100, from 24 hours before the
  #   start until the lesson ends. OpenWeather's page doesn't say whether a block's time is where
  #   its 3 hours start or end, so the card takes the highest chance among the blocks on either
  #   side: every block given for a time within 3 hours of the lesson.
  # - words: NEA's forecast, "Thundery showers". A lesson starting within 2 hours uses the 2-hour
  #   forecast of the nearest area; a later one uses its region's 24-hour forecast for the part of
  #   the day it starts in.
  # - sky: what kind of sky the words describe, for the card's icon (Copy.rain_sky): "thunder".
  # - line: "60% chance of rain · Thundery showers".
  # - check: from 1 hour before the start until the start, whether rain fell in the last hour at a
  #   station within 2 km of the place (or at the nearest station), with the message the coach can
  #   send the student when it did.
  #
  # A lesson with nothing to say (no picked place, too far ahead, nothing kept) isn't in the answer.
  #
  # A group class is read the same way (Decided, Joshua, 9 Dec 2026), while it is open. Its rain
  # check has no message to send: a class has several students and a chat is with one.
  #
  # When what is kept has fallen behind (a test server that sleeps runs no jobs while asleep),
  # building a card asks RefreshRainJob to run now, at most once every 2 minutes; the card shows
  # the result the next time it is loaded.
  class Cards
    BLOCK = 3.hours
    TWO_HOUR_AHEAD = 2.hours
    # What was kept longer ago than this says nothing: the job stopped, or the source did.
    FORECAST_LIFE = 6.hours
    READING_LIFE = 15.minutes
    # How far behind its usual rhythm the job may be before a card asks for a run.
    LATE = 10.minutes
    NUDGE_EVERY = 2.minutes
    NUDGE_KEY = "rain/nudged".freeze

    def self.for(lessons, now:)
      new(lessons, now: now).call
    end

    def initialize(lessons, now:)
      @now = now
      @lessons = lessons.select { shows?(_1) }
    end

    def call
      nudge if @lessons.any? && behind?
      @lessons.each_with_object({}) do |lesson, out|
        card = card(lesson)
        out[lesson.id] = card if card
      end
    end

    private

    def shows?(lesson)
      lesson.place_id.present? && on?(lesson) &&
        @now < lesson.ends_at && @now >= lesson.starts_at - FORECAST_AHEAD
    end

    def on?(event)
      event.is_a?(GroupClass) ? event.status == CLASS_STATUS : STATUSES.include?(event.status)
    end

    def card(lesson)
      place = places[lesson.place_id]
      chance = chance(lesson)
      words = words(lesson, place)
      check = check(lesson, place)
      return nil unless chance || words || check

      { chance: chance, words: words, sky: Copy.rain_sky(words, lesson.starts_at), line: Copy.rain_line(chance, words), check: check }
    end

    def chance(lesson)
      forecast = forecasts[lesson.place_id]
      return nil unless forecast && forecast.fetched_at > @now - FORECAST_LIFE

      forecast.blocks.filter_map do |block|
        at = time(block["at"])
        block["chance"] if at > lesson.starts_at - BLOCK && at < lesson.ends_at + BLOCK
      end.max
    end

    def words(lesson, place)
      return nil unless positioned?(place)

      Copy.rain_words(area_words(lesson, place) || region_words(lesson, place))
    end

    def area_words(lesson, place)
      two_hour = feeds[WeatherFeed::TWO_HOUR]&.payload
      return nil unless two_hour && two_hour["to"].present? && lesson.starts_at <= @now + TWO_HOUR_AHEAD
      return nil unless time(two_hour["to"]) > @now

      nearest(two_hour["areas"], place) { [ _1["latitude"], _1["longitude"] ] }&.fetch("words", nil)
    end

    def region_words(lesson, place)
      periods = feeds[WeatherFeed::DAY]&.payload&.fetch("periods", nil)
      at = [ lesson.starts_at, @now ].max
      period = Array(periods).find { time(_1["from"]) <= at && at < time(_1["to"]) }
      return nil unless period

      region = nearest(REGIONS.keys, place) { REGIONS.fetch(_1) }
      period["regions"][region]
    end

    def check(lesson, place)
      return nil unless @now >= lesson.starts_at - CHECK_AHEAD && @now < lesson.starts_at && positioned?(place)

      rain = feeds[WeatherFeed::RAIN]&.payload
      readings = Array(rain && rain["readings"]).select { time(_1["at"]) > @now - CHECK_AHEAD }
      return nil unless readings.any? { time(_1["at"]) > @now - READING_LIFE }

      stations = near_stations(rain["stations"] || {}, place)
      rained = readings.any? { |reading| stations.any? { (reading["wet"] || {})[_1].to_f.positive? } }
      { rained: rained, line: Copy.rain_check_line(lesson.location_name, rained), ask: (ask(lesson) if rained) }
    end

    # The message the coach can send, shown to them first. A lesson link nobody has confirmed yet
    # has no student to ask, and neither has a group class (it has several).
    def ask(lesson)
      return nil unless lesson.is_a?(Lesson) && lesson.payer

      name = Copy.first_name(lesson.payer.name)
      { label: Copy.rain_ask_label(name), message: Copy.rain_ask_message(name, lesson.location_name, lesson.starts_at) }
    end

    # The ids of the stations within NEAR_KM of the place, or of the nearest one when none is.
    def near_stations(stations, place)
      away = stations.transform_values { Rain.km_between(place.latitude, place.longitude, _1[0], _1[1]) }
      near = away.select { |_, km| km <= NEAR_KM }.keys
      near.presence || [ away.min_by { |_, km| km }&.first ].compact
    end

    def nearest(items, place)
      Array(items).min_by do |item|
        latitude, longitude = yield(item)
        Rain.km_between(place.latitude, place.longitude, latitude, longitude)
      end
    end

    def positioned?(place) = place&.latitude.present? && place.longitude.present?

    def behind?
      words_at = feeds[WeatherFeed::TWO_HOUR]&.fetched_at
      return true if Rain.nea && (words_at.nil? || words_at < @now - Refresh::TWO_HOUR_EVERY - LATE)

      Rain.forecaster.present? && @lessons.any? do |lesson|
        asked_at = forecasts[lesson.place_id]&.fetched_at
        asked_at.nil? || asked_at < @now - Refresh::FORECAST_EVERY - LATE
      end
    end

    def nudge
      RefreshRainJob.perform_later if Rails.cache.write(NUDGE_KEY, true, expires_in: NUDGE_EVERY, unless_exist: true)
    end

    def time(text) = Time.zone.iso8601(text)

    def places = @places ||= Place.where(id: @lessons.map(&:place_id).uniq).index_by(&:id)
    def forecasts = @forecasts ||= RainForecast.where(place_id: @lessons.map(&:place_id).uniq).index_by(&:place_id)
    def feeds = @feeds ||= WeatherFeed.all.index_by(&:name)
  end
end
