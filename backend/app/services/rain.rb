# Rain on the coach's lesson cards (spec, "Weather on the lesson card", 8 Dec 2026): the chance of
# rain for the lesson's time from OpenWeather and, in the hour before the lesson starts, whether rain
# fell near its place. NEA's forecast in words is neither shown nor read (Joshua, 9 Dec 2026).
#
# Nothing is asked for while a card is built. RefreshRainJob asks the sources every 5 minutes, for
# the places with a lesson in the next 24 hours, and keeps the answers (RainForecast, WeatherFeed);
# Rain::Cards reads only what is kept.
#
# OPENWEATHER_API_KEY turns the percentage on. NEA's rain readings need no key and are read in
# production only; DATA_GOV_SG_API_KEY, when set, is sent with each request (data.gov.sg allows more requests
# with one). Tests put Rain::Fake in place of both.
#
# The sources answer:
#   forecaster.forecast(latitude, longitude) -> [Block]: the chance of rain in 3-hour blocks
#   nea.rainfall(date:) -> a WeatherFeed payload: the readings of that day's last 2 hours or so
module Rain
  # A source couldn't be reached, or refused the request.
  class Unavailable < StandardError; end

  # One 3-hour block of OpenWeather's forecast: the time it is given for, and the chance of rain
  # from 0 to 100.
  Block = Data.define(:at, :chance)

  # The chance of rain shows from 24 hours before the lesson starts, and OpenWeather is asked about
  # a place only from then (Decided, 8 Dec 2026).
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

  EARTH_KM = 6371.0

  LOADING_KEY = "rain/loading".freeze
  # A run a card asked for that isn't done by then isn't waited for any longer.
  LOADING_LIFE = 30.seconds

  class << self
    attr_writer :forecaster, :nea
  end

  def self.forecaster
    return @forecaster if defined?(@forecaster)

    key = ENV["OPENWEATHER_API_KEY"].presence
    @forecaster = key && OpenWeather.new(api_key: key)
  end

  def self.nea
    return @nea if defined?(@nea)

    @nea = Rails.env.production? ? Nea.new(api_key: ENV["DATA_GOV_SG_API_KEY"].presence) : nil
  end

  def self.on? = !forecaster.nil? || !nea.nil?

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
