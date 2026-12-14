require "digest"

module Explore
  # Who Find a coach shows, and in what order (spec, "Find a coach, 14 Dec 2026"). One answer for hicoach.app's
  # page and the app's screen.
  #
  #   sport: the sport's key from Explore::Sports ("tennis"), or nil for any; the coach needs a rate for it.
  #   tags:  keys of CoachProfile::TAGS; a coach shows only with every one of them.
  #   area:  an Explore::Areas key, or nil for anywhere in Singapore. An unknown key counts as nil: the page
  #          only offers the list.
  #   page:  from 1, 20 coaches a page.
  #
  # The order: with an area, the nearest first (straight line to where the trips start; a coach with no
  # position comes after those with one). Without one, verified coaches first. Inside each, an order that is
  # the same for everyone for the whole Singapore day and changes the next day. Ratings don't set the order.
  #
  # A card never says where the trips start: only the distance in whole km, from the area's centre.
  class Search
    PER_PAGE = 20
    ZONE = "Asia/Singapore".freeze

    # sports: [{ key:, name:, rate_cents: }] by name; tags: [{ key:, label: }] in CoachProfile::TAGS order;
    # distance_km is a whole number (0 is under 1 km), nil without an area or a position.
    Card = Data.define(:coach_id, :slug, :name, :photo_link, :sports, :tags, :verified, :distance_km, :distance_line)
    Result = Data.define(:cards, :page, :more)

    def self.call(sport: nil, tags: [], area: nil, page: 1, now: Time.current)
      new(sport: sport, tags: tags, area: area, page: page, now: now).call
    end

    def initialize(sport:, tags:, area:, page:, now:)
      @sport = sport.to_s.presence
      @tags = Array(tags).map(&:to_s).uniq
      @area = Areas.find(area)
      @page = [ page.to_i, 1 ].max
      @now = now
      @day = now.in_time_zone(ZONE).to_date.iso8601
    end

    def call
      rows = Listed.coaches(now: @now).filter_map { |coach| row(coach) }
      rows = rows.sort_by { order_key(_1) }
      from = (@page - 1) * PER_PAGE
      Result.new(cards: rows.slice(from, PER_PAGE).to_a.map { card(_1) }, page: @page, more: rows.size > from + PER_PAGE)
    end

    private

    Row = Data.define(:coach, :sports, :km)

    def row(coach)
      return unless (@tags - coach.tags).empty?

      sports = Requests::Book.coach_sports(coach)
      return if @sport && sports.none? { Sports.key(_1.sport) == @sport }

      Row.new(coach: coach, sports: sports, km: kilometres(coach))
    end

    def kilometres(coach)
      place = coach.trips_start_place
      Areas.km(@area, place.latitude, place.longitude) if @area && place&.position?(@now)
    end

    def order_key(row)
      daily = Digest::SHA256.hexdigest("#{@day}:#{row.coach.id}")
      if @area
        [ row.km ? 0 : 1, row.km || 0, daily ]
      else
        [ row.coach.verified? ? 0 : 1, 0, daily ]
      end
    end

    def card(row)
      coach = row.coach
      km = row.km&.round
      Card.new(coach_id: coach.id, slug: coach.slug, name: coach.user.name, photo_link: coach.photo_link,
               sports: row.sports.map { { key: Sports.key(_1.sport), name: _1.sport.name, rate_cents: _1.hourly_rate_cents } },
               tags: CoachProfile::TAGS.filter_map { |key, label| { key: key, label: label } if coach.tags.include?(key) },
               verified: coach.verified?, distance_km: km, distance_line: km && distance_line(km))
    end

    def distance_line(km) = "#{km.zero? ? 'Under 1 km' : "About #{km} km"} from #{@area.name}"
  end
end
