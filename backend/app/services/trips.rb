# The travel distance between two saved places, from Google Maps (spec, "Distance surcharges": the
# distance from the coach's location to the lesson's place). It is the driving distance along the
# route Google suggests, one way, without live traffic, so the same two places always give the
# same answer.
#
# The key is GOOGLE_MAPS_API_KEY, the one place search uses; without it no distance is measured.
# Tests put Trips::Fake in place of the meter.
#
# A meter answers:
#   route(from_google_place_id, to_google_place_id) -> Route, or nil when Google finds no route
#
# What may be kept (Google's Routes policies, read 9 Dec 2026): Google's content may be stored only
# where its terms say so, and they don't say so for a distance. So the distance is never saved: a
# lesson keeps the charge it led to (Surcharges). An answer is remembered for 10 minutes only, so
# the New lesson form's checks and the save that follows ask Google once.
module Trips
  # One trip: how far it is and how long it takes.
  Route = Data.define(:metres, :seconds)

  # Google couldn't be reached, or refused the request.
  class Unavailable < StandardError; end
  # Asking would use more of this month's free requests than `free_only` allows.
  class NoneLeft < StandardError; end
  # The same for the login's own share of the month (RouteRequestShare).
  class ShareUsed < NoneLeft; end

  KEPT_FOR = 10.minutes
  # After Google couldn't be reached it isn't asked again for this long.
  DOWN_FOR = 1.minute
  DOWN_KEY = "trips/down".freeze
  # How many trips Google is asked for at the same time.
  AT_ONCE = 8
  # What is remembered for a pair with no route between them.
  NO_ROUTE = :none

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
  # Unavailable when there is no key or Google can't be reached. by: as for routes.
  def self.metres(from:, to:, by: nil) = routes([ [ from, to ] ], by: by).values.first&.metres

  # { [from, to] => Route or nil } for pairs of Places, each pair asked for once. Raises Unavailable
  # like metres, also when only one of them can't be measured. by: the login they are measured for, whose
  # share of the month they count in. free_only: the most requests Google may have had this month, these
  # included; NoneLeft is raised, and nothing asked, when it would be more or past that login's share.
  def self.routes(pairs, by: nil, free_only: nil)
    raise Unavailable, "no Google Maps key" unless on?

    known = pairs.uniq.index_with { |from, to| remembered(from, to) }
    missing = known.select { |_, route| route.nil? }.keys
    ask(missing, by: by, free_only: free_only).each { |pair, route| known[pair] = remember(*pair, route || NO_ROUTE) } if missing.any?
    known.transform_values { _1 == NO_ROUTE ? nil : _1 }
  end

  # The requests run side by side; only the meter is used in the threads, never the database.
  def self.ask(pairs, by:, free_only:)
    raise Unavailable, "Google couldn't be reached a moment ago" if Rails.cache.read(DOWN_KEY)

    RouteRequestCount.add(pairs.size, by: by, free_only: free_only)
    meter = self.meter
    pairs.each_slice(AT_ONCE).flat_map do |slice|
      slice.map do |pair|
        ids = pair.map(&:google_place_id)
        Thread.new { meter.route(*ids) }.tap { _1.report_on_exception = false }
      end.zip(slice).map { |thread, pair| [ pair, thread.value ] }
    end
  rescue Unavailable
    Rails.cache.write(DOWN_KEY, true, expires_in: DOWN_FOR)
    raise
  end

  def self.remembered(from, to)
    from.google_place_id == to.google_place_id ? Route.new(metres: 0, seconds: 0) : Rails.cache.read(cache_key(from, to))
  end

  def self.remember(from, to, route)
    Rails.cache.write(cache_key(from, to), route, expires_in: KEPT_FOR)
    route
  end

  def self.cache_key(from, to) = "trips/2/#{from.google_place_id}/#{to.google_place_id}"
  private_class_method :ask, :remembered, :remember, :cache_key
end
