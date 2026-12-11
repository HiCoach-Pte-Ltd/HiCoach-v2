module Rain
  # What the coach's lesson cards say about rain (spec, "Weather on the lesson card", 8 Dec 2026),
  # for a list of lessons, read only from what RefreshRainJob has kept:
  #
  #   { lesson.id => { chance:, line:, card_line:, check: } }
  #
  # - chance: OpenWeather's chance of rain for the lesson's time, 0 to 100, from 24 hours before the
  #   start until the lesson ends. OpenWeather's page doesn't say whether a block's time is where
  #   its 3 hours start or end, so the card takes the highest chance among the blocks on either
  #   side: every block given for a time within 3 hours of the lesson.
  # - line: "60% chance of rain", for the lesson's page.
  # - card_line: the card's one line, the chance and the rain check together, "60% · no rain as of
  #   3:55 pm" (Copy.rain_card_line). NEA's forecast in words is no longer shown (Joshua, 9 Dec
  #   2026: only whether it will rain).
  # - check: from 1 hour before the start, whether rain fell in the last hour at a station within 2 km
  #   of the place (or at the nearest station), with the message the coach can send the student when
  #   it did. From the start until the lesson ends it stays as it was at the start, with no message
  #   (Decided, Joshua, 10 Dec 2026).
  #
  # A lesson with nothing to say (no picked place, too far ahead, nothing kept) isn't in the answer.
  #
  # A group class is read the same way (Decided, Joshua, 9 Dec 2026), while it is open. Its rain
  # check has no message to send: a class has several students and a chat is with one.
  #
  # When what is kept has fallen behind (a test server that sleeps runs no jobs while asleep),
  # building a card asks RefreshRainJob to run now, at most once every 2 minutes; the card shows
  # the result the next time it is loaded, which Home does by itself (Rain.loading?).
  class Cards
    BLOCK = 3.hours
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
      cards
    end

    # The same without asking for a run, for what the run itself reads (Rain::Notices).
    def cards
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
      check = check(lesson, place)
      return nil unless chance || check

      { chance: chance, line: Copy.rain_line(chance),
        card_line: Copy.rain_card_line(chance, check&.fetch(:rained), as_of: check&.fetch(:as_of), started: started?(lesson)),
        check: check&.except(:as_of) }
    end

    def chance(lesson)
      forecast = forecasts[lesson.place_id]
      return nil unless forecast && forecast.fetched_at > @now - FORECAST_LIFE

      forecast.blocks.filter_map do |block|
        at = time(block["at"])
        block["chance"] if at > lesson.starts_at - BLOCK && at < lesson.ends_at + BLOCK
      end.max
    end

    def check(lesson, place)
      return nil unless @now >= lesson.starts_at - CHECK_AHEAD && positioned?(place)

      at = [ @now, lesson.starts_at ].min
      rain = feeds[WeatherFeed::RAIN]&.payload
      readings = Array(rain && rain["readings"]).select { time(_1["at"]) > at - CHECK_AHEAD && time(_1["at"]) <= at }
      return nil unless readings.any? { time(_1["at"]) > at - READING_LIFE }

      stations = near_stations(rain["stations"] || {}, place)
      readings = readings.map { { at: time(_1["at"]), mm: (_1["mm"] || {}).slice(*stations) } }.reject { _1[:mm].empty? }
      return nil if readings.empty?

      rained = readings.any? { |reading| reading[:mm].values.any?(&:positive?) }
      as_of = as_of(readings)
      started = started?(lesson)
      { rained: rained, as_of: as_of, line: Copy.rain_check_line(lesson.location_name, rained, as_of: as_of, started: started),
        ask: (ask(lesson) if rained && !started) }
    end

    # The time a dry card speaks for: the newest reading, or the one before while some of the nearby
    # stations in it are still to come. readings are in time order.
    def as_of(readings)
      newest, before = readings.reverse
      (before && newest[:mm].size < before[:mm].size ? before : newest)[:at]
    end

    def started?(lesson) = @now >= lesson.starts_at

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

    def positioned?(place) = place&.latitude.present? && place.longitude.present?

    # Behind when, with a lesson starting within the next hour or so, the rain readings weren't
    # added to on the job's last runs, or when a lesson place's chance of rain is overdue.
    def behind?
      if Rain.nea && Refresh.readings_due?(@lessons, @now)
        read_at = feeds[WeatherFeed::RAIN]&.fetched_at
        return true if read_at.nil? || read_at < @now - Refresh::EVERY - LATE
      end

      Rain.forecaster.present? && @lessons.any? do |lesson|
        asked_at = forecasts[lesson.place_id]&.fetched_at
        asked_at.nil? || asked_at < @now - Refresh::FORECAST_EVERY - LATE
      end
    end

    def nudge
      return unless Rails.cache.write(NUDGE_KEY, true, expires_in: NUDGE_EVERY, unless_exist: true)

      Rain.loading!
      RefreshRainJob.perform_later
    end

    def time(text) = Time.zone.iso8601(text)

    def places = @places ||= Place.where(id: @lessons.map(&:place_id).uniq).index_by(&:id)
    def forecasts = @forecasts ||= RainForecast.where(place_id: @lessons.map(&:place_id).uniq).index_by(&:place_id)
    def feeds = @feeds ||= WeatherFeed.all.index_by(&:name)
  end
end
