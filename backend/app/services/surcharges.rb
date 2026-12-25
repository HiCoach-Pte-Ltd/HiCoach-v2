# The distance charge on a lesson (spec, "Distance surcharges"): the coach's charge for the trip
# from where their trips start to the lesson's place, once for each lesson, however long it runs.
#
# A coach's distance charges are tiers, nearest first: [{"km" => 5, "cents" => 3000}, ...]. A tier
# applies from its distance up to the next tier's. A lesson keeps the tiers it was booked with, so
# a later change in Settings doesn't reach it; when its place changes, the charge is worked out
# again from those tiers.
#
# There is no charge when there is nothing to measure: the coach has set no distance charges, hasn't
# picked where their trips start, or the lesson's place was typed and not picked (it has no map
# position). When Google can't measure the distance, a new lesson is made with no charge and the
# form says so; a change of place is refused until it can (Lessons::EditDetails).
module Surcharges
  # cents: the charge, 0 for none. km: the distance the charge starts at; nil for none.
  # why: :charged, or why there is no charge: :near (closer than the first distance), :no_tiers,
  # :no_start, :no_place, :no_route (Google finds no way there) or :unmeasured (Google didn't answer).
  Quote = Data.define(:cents, :km, :why) do
    def charged? = cents.positive?

    # What a lesson or a series keeps of it.
    def columns = { surcharge_cents: cents, surcharge_km: km }
  end

  # The charge for a trip to the place, with the coach's own tiers or the ones a lesson was booked
  # with. strict: raise Trips::Unavailable when Google can't measure, instead of answering no charge.
  # by: the login it is measured for (RouteRequestShare), the coach unless told otherwise; nil for HiCoach's staff.
  def self.quote(coach_profile, place, tiers: coach_profile.surcharge_tiers, strict: false, by: coach_profile.user)
    return none(:no_tiers) if tiers.blank?

    start = coach_profile.trips_start_place
    return none(:no_start) if start.nil?
    return none(:no_place) if place.nil?

    metres = Trips.metres(from: start, to: place, by: by)
    metres.nil? ? none(:no_route) : for_metres(tiers, metres)
  rescue Trips::Unavailable
    raise if strict

    none(:unmeasured)
  end

  # The tier a distance falls in: the farthest one it reaches. 5,000 m reaches a 5 km tier.
  def self.for_metres(tiers, metres)
    tier = tiers.select { metres >= _1["km"] * 1000 }.last
    tier ? Quote.new(cents: tier["cents"], km: tier["km"], why: :charged) : none(:near)
  end

  def self.none(why) = Quote.new(cents: 0, km: nil, why: why)
end
