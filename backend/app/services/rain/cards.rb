module Rain
  # What the coach's lesson cards say about rain (spec, "Weather on the lesson card"), for a list of
  # lessons, read only from what RefreshRainJob has kept:
  #
  #   { lesson.id => { forecast:, line:, card_line:, check: } }
  #
  # - forecast: NEA's forecast for the lesson's time (Joshua, 12 Dec 2026), from 24 hours before the
  #   start until the lesson ends: NEA's own words when they mean rain, "Thundery showers", or else
  #   "No rain forecast". A lesson whose rest falls within the 2-hour forecast's period uses its
  #   nearest area's words; any other uses its region's 24-hour forecast for the parts of the day
  #   it touches, the wettest words winning (Rain.wettest).
  # - line: "NEA's forecast: thundery showers" or "NEA's forecast: no rain", for the lesson's page.
  # - card_line: the card's one line, the forecast and the rain check together, "Thundery showers ·
  #   no rain as of 3:55 pm" (Copy.rain_card_line).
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
    # What was kept longer ago than this says nothing: the job stopped, or the source did.
    TWO_HOUR_LIFE = 1.hour
    DAY_LIFE = 6.hours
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
      words = words(lesson, place)
      check = check(lesson, place)
      return nil unless words || check

      forecast = (Copy.rain_forecast(words) if words)
      { forecast: forecast, line: (Copy.rain_line(words) if words),
        card_line: Copy.rain_card_line(forecast, check&.fetch(:rained), as_of: check&.fetch(:as_of), started: started?(lesson)),
        check: check&.except(:as_of) }
    end

    # NEA's words for the rest of the lesson, or nil with no fresh forecast for it.
    def words(lesson, place)
      return nil unless positioned?(place)

      from = [ lesson.starts_at, @now ].max
      area_words(from, place) || region_words(from, lesson.ends_at, place)
    end

    def area_words(from, place)
      feed = fresh(WeatherFeed::TWO_HOUR, TWO_HOUR_LIFE)
      return nil unless feed && feed.payload["from"].present? && feed.payload["to"].present?
      return nil unless (time(feed.payload["from"])...time(feed.payload["to"])).cover?(from)

      nearest(feed.payload["areas"], place) { [ _1["latitude"], _1["longitude"] ] }&.fetch("words", nil)
    end

    def region_words(from, to, place)
      periods = Array(fresh(WeatherFeed::DAY, DAY_LIFE)&.payload&.fetch("periods", nil))
      region = nearest(REGIONS.keys, place) { REGIONS.fetch(_1) }
      words = periods.sort_by { time(_1["from"]) }
                     .select { time(_1["from"]) < to && time(_1["to"]) > from }
                     .filter_map { _1["regions"][region] }
      Rain.wettest(words)
    end

    def fresh(name, life)
      feed = feeds[name]
      feed if feed && feed.fetched_at > @now - life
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

    def nearest(items, place)
      Array(items).min_by do |item|
        latitude, longitude = yield(item)
        Rain.km_between(place.latitude, place.longitude, latitude, longitude)
      end
    end

    def positioned?(place) = place&.latitude.present? && place.longitude.present?

    # Behind when a forecast wasn't read again on time, or when, with a lesson starting within the
    # next hour or so, the rain readings weren't added to on the job's last runs.
    def behind?
      return false unless Rain.nea

      late?(WeatherFeed::TWO_HOUR, Refresh::TWO_HOUR_EVERY) || late?(WeatherFeed::DAY, Refresh::DAY_EVERY) ||
        (Refresh.readings_due?(@lessons, @now) && late?(WeatherFeed::RAIN, Refresh::EVERY))
    end

    def late?(name, every)
      read_at = feeds[name]&.fetched_at
      read_at.nil? || read_at < @now - every - LATE
    end

    def nudge
      return unless Rails.cache.write(NUDGE_KEY, true, expires_in: NUDGE_EVERY, unless_exist: true)

      Rain.loading!
      RefreshRainJob.perform_later
    end

    def time(text) = Time.zone.iso8601(text)

    def places = @places ||= Place.where(id: @lessons.map(&:place_id).uniq).index_by(&:id)
    def feeds = @feeds ||= WeatherFeed.all.index_by(&:name)
  end
end
