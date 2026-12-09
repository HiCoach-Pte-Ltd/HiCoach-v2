# The travel distance between two saved places, from Google Maps (spec, "Distance surcharges": the
# distance from the coach's location to the lesson's place). It is the driving distance along the
# route Google suggests, one way, without live traffic, so the same two places always give the
# same answer.
#
# The key is GOOGLE_MAPS_API_KEY, the one place search uses; without it no distance is measured.
# Tests put Trips::Fake in place of the meter.
#
# A meter answers:
#   metres(from_google_place_id, to_google_place_id) -> Integer, or nil when Google finds no route
#
# What may be kept (Google's Routes policies, read 9 Dec 2026): Google's content may be stored only
# where its terms say so, and they don't say so for a distance. So the distance is never saved: a
# lesson keeps the charge it led to (Surcharges). An answer is remembered for 10 minutes only, so
# the New lesson form's checks and the save that follows ask Google once.
module Trips
  # Google couldn't be reached, or refused the request.
  class Unavailable < StandardError; end

  KEPT_FOR = 10.minutes
  # After Google couldn't be reached it isn't asked again for this long.
  DOWN_FOR = 1.minute
  DOWN_KEY = "trips/down".freeze

  def self.meter
    return @meter if defined?(@meter)

    key = ENV["GOOGLE_MAPS_API_KEY"].presence
    @meter = key && Google.new(api_key: key)
  end

  class << self
    attr_writer :meter
  end

  def self.on? = !meter.nil?

  # The metres from one Place to another, or nil when Google finds no route between them. Raises
  # Unavailable when there is no key or Google can't be reached.
  def self.metres(from:, to:)
    raise Unavailable, "no Google Maps key" unless on?
    return 0 if from.google_place_id == to.google_place_id
    raise Unavailable, "Google couldn't be reached a moment ago" if Rails.cache.read(DOWN_KEY)

    Rails.cache.fetch("trips/#{from.google_place_id}/#{to.google_place_id}", expires_in: KEPT_FOR) do
      ask(from.google_place_id, to.google_place_id)
    end
  end

  def self.ask(from_id, to_id)
    meter.metres(from_id, to_id)
  rescue Unavailable
    Rails.cache.write(DOWN_KEY, true, expires_in: DOWN_FOR)
    raise
  end
  private_class_method :ask
end
