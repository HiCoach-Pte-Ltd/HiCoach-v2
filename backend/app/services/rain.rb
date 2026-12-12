# Rain on the coach's lesson cards (spec, "Weather on the lesson card"): NEA's forecast for the
# lesson's time, in NEA's words when they mean rain (Joshua, 12 Dec 2026: "let's just use NEA's
# forecast"), and, from the hour before the lesson starts, whether rain fell near its place.
#
# Nothing is asked for while a card is built. RefreshRainJob asks NEA every 5 minutes, while a
# lesson with a picked place is within 24 hours, and keeps the answers (WeatherFeed); Rain::Cards
# reads only what is kept.
#
# NEA's feeds need no key and are read in production only; DATA_GOV_SG_API_KEY, when set, is sent
# with each request (data.gov.sg allows more requests with one). Tests put Rain::Fake::Nea in its
# place.
#
# NEA answers (each a WeatherFeed payload):
#   nea.two_hour            the 2-hour forecast for each of 47 areas
#   nea.twenty_four_hour    the 24-hour forecast for five regions, in parts of the day
#   nea.rainfall(date:)     the readings of that day's last 2 hours or so
module Rain
  # A source couldn't be reached, or refused the request.
  class Unavailable < StandardError; end

  # The forecast shows from 24 hours before the lesson starts until it ends (Decided, 8 Dec 2026).
  FORECAST_AHEAD = 24.hours
  # The rain check shows from 1 hour before the start and looks back 1 hour; from the start until the
  # lesson ends it stays as it was at the start.
  CHECK_AHEAD = 1.hour
  # Rain counts when it fell at a station within 2 km of the place; with no station that close, at
  # the nearest one.
  NEAR_KM = 2.0
  # The lessons a card can show rain for.
  STATUSES = %w[confirmed waiting_for_student].freeze
  # A group class's card shows rain while the class is open.
  CLASS_STATUS = "open".freeze

  # The five regions of NEA's 24-hour forecast, at the points NEA's own feeds label them with
  # (regionMetadata of api-open.data.gov.sg/v2/real-time/api/psi, read 9 Dec 2026). A place belongs
  # to the region whose point is nearest.
  REGIONS = {
    "north" => [ 1.41803, 103.82 ], "south" => [ 1.29587, 103.82 ], "east" => [ 1.35735, 103.94 ],
    "west" => [ 1.35735, 103.7 ], "central" => [ 1.35735, 103.82 ]
  }.freeze

  EARTH_KM = 6371.0

  LOADING_KEY = "rain/loading".freeze
  # A run a card asked for that isn't done by then isn't waited for any longer.
  LOADING_LIFE = 30.seconds

  class << self
    attr_writer :nea
  end

  def self.nea
    return @nea if defined?(@nea)

    @nea = Rails.env.production? ? Nea.new(api_key: ENV["DATA_GOV_SG_API_KEY"].presence) : nil
  end

  def self.on? = !nea.nil?

  # How wet NEA's words are (Recommended: Claude's choice, 12 Dec 2026), to pick the wettest of the
  # forecasts a lesson touches: 0 for words that don't mean rain, 3 for thundery or heavy, 1 for
  # light, passing or drizzle, 2 for any other rain ("Showers", "Moderate Rain").
  def self.wetness(words)
    text = words.to_s.downcase
    return 0 unless text.match?(/rain|shower|drizzle|thunder/)
    return 3 if text.match?(/thunder|heavy/)
    return 1 if text.match?(/light|passing|drizzle/)

    2
  end

  # The wettest of NEA's words, the earliest among equals. words are in time order.
  def self.wettest(words)
    words.each_with_index.max_by { |text, index| [ wetness(text), -index ] }&.first
  end

  # Whether a run a card asked for is still under way, so the app loads Home again by itself.
  def self.loading? = Rails.cache.exist?(LOADING_KEY)
  def self.loading! = Rails.cache.write(LOADING_KEY, true, expires_in: LOADING_LIFE)
  def self.loaded! = Rails.cache.delete(LOADING_KEY)

  # The distance between two map positions in km, as the crow flies.
  def self.km_between(latitude, longitude, other_latitude, other_longitude)
    lat1, lat2 = radians(latitude), radians(other_latitude)
    half_lat = (lat2 - lat1) / 2
    half_lng = (radians(other_longitude) - radians(longitude)) / 2
    a = Math.sin(half_lat)**2 + Math.cos(lat1) * Math.cos(lat2) * Math.sin(half_lng)**2
    2 * EARTH_KM * Math.asin(Math.sqrt(a))
  end

  def self.radians(degrees) = degrees.to_f * Math::PI / 180
  private_class_method :radians
end
