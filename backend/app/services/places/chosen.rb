module Places
  # A place a student picked from the suggestions on one of their pages, read from the ticket the
  # page sent back (Places::Ticket): the name it was shown under, the saved place, and the coach's
  # distance charge for a trip to it (spec, "Distance surcharges"). When Google can't measure the
  # trip the place isn't taken: a student's pick never leaves the coach's charge out.
  module Chosen
    Pick = Data.define(:name, :place, :quote)

    NAME_MAX = 120

    # by: the login that picked it, whose share of the month's distances it counts in; nil for HiCoach's staff.
    # tiers: the distances to charge by, the coach's own unless a lesson keeps its own copy.
    # Raises Requests::Refused: place_pick (a wrong or old ticket), place_not_found,
    # places_unavailable, link_distance_unmeasured.
    def self.read(coach_profile, ticket, by:, now:, session: nil, tiers: coach_profile.surcharge_tiers)
      picked = Ticket.read(ticket)
      refuse("place_pick") if picked.nil?
      place = Places.pick(picked.google_place_id, session: session, now: now)
      Pick.new(name: picked.name.first(NAME_MAX), place: place,
               quote: Surcharges.quote(coach_profile, place, tiers: tiers, strict: true, by: by))
    rescue NotFound
      refuse("place_not_found")
    rescue Unavailable
      refuse("places_unavailable")
    rescue Trips::Unavailable
      refuse("link_distance_unmeasured")
    end

    def self.refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
    private_class_method :refuse
  end
end
