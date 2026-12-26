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
  # position comes after those with one). Without one, verified coaches first (a coach whose ID alone was checked comes with the rest). Inside each, an order that is
  # the same for everyone for the whole Singapore day and changes the next day. Ratings don't set the order.
  #
  # A card never says where the trips start: only the distance in whole km, from the area's centre.
  class Search
    PER_PAGE = 20
    ZONE = "Asia/Singapore".freeze
    # A card names this many sports when no sport is picked, then "and 1 more".
    SPORTS_SHOWN = 2

    # sports: [{ key:, name:, rate_cents: }] by name; sport_lines: what the card says about them ("Tennis,
    # S$80 an hour"): only the sport picked, or the first two and "and 1 more"; tags: [{ key:, label: }] in
    # CoachProfile::TAGS order; distance_km is a whole number (0 is under 1 km), nil without an area or a
    # position. rating: the coach's Reviews::Rating, read for the whole page at once.
    Card = Data.define(:coach_id, :slug, :name, :photo_link, :sports, :sport_lines, :tags, :badge, :distance_km, :distance_line, :rating)
    Result = Data.define(:cards, :page, :more)
    MAX_PAGE = 10_000

    # coaches: Listed.coaches, for a screen that has read them.
    def self.call(sport: nil, tags: [], area: nil, page: 1, now: Time.current, coaches: Listed.coaches(now: now))
      new(sport: sport, tags: tags, area: area, page: page, now: now).call(coaches)
    end

    def initialize(sport:, tags:, area:, page:, now:)
      @sport = sport.to_s.presence
      @tags = Array(tags).map(&:to_s).uniq
      @area = Areas.find(area)
      # Capped so a made-up page number in an address can't overflow the slice; no list is that long.
      @page = page.to_i.clamp(1, MAX_PAGE)
      @now = now
      @day = now.in_time_zone(ZONE).to_date.iso8601
    end

    # The cards of these coaches as given, in their order, with the distance from the area: "Your favourites"
    # (Favourites::For), which no sport or tag narrows.
    def self.cards(coaches, area: nil, now: Time.current)
      new(sport: nil, tags: [], area: area, page: 1, now: now).cards_of(coaches)
    end

    def call(coaches)
      rows = coaches.filter_map { |coach| row(coach) }
      rows = rows.sort_by { order_key(_1) }
      from = (@page - 1) * PER_PAGE
      Result.new(cards: cards(rows.slice(from, PER_PAGE).to_a), page: @page, more: rows.size > from + PER_PAGE)
    end

    def cards_of(coaches) = cards(coaches.map { row(_1) })

    private

    def cards(rows)
      ratings = Reviews::Rating.many(rows.map { _1.coach.id })
      Coach::Media.ready(rows.map { _1.coach.photo_key })
      rows.map { card(_1, ratings.fetch(_1.coach.id)) }
    end

    Row = Data.define(:coach, :sports, :km)

    def row(coach)
      return unless (@tags - tags_of(coach)).empty?

      sports = Requests::Book.coach_sports(coach)
      return if @sport && sports.none? { Sports.key(_1.sport) == @sport }

      Row.new(coach: coach, sports: sports, km: kilometres(coach))
    end

    # The tags the coach ticked, and "Group lessons" while they have an open class to come (Joshua, 21 Dec 2026).
    def tags_of(coach)
      @with_classes ||= Classes.with_classes(@now)
      @with_classes.include?(coach.id) ? coach.tags | %w[group_lessons] : coach.tags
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

    def card(row, rating)
      coach = row.coach
      km = row.km&.round
      Card.new(coach_id: coach.id, slug: coach.slug, name: coach.user.name, photo_link: coach.photo_link,
               sports: row.sports.map { { key: Sports.key(_1.sport), name: _1.sport.name, rate_cents: _1.hourly_rate_cents } },
               sport_lines: sport_lines(row.sports),
               tags: CoachProfile::TAGS.filter_map { |key, label| { key: key, label: label } if tags_of(coach).include?(key) },
               badge: Coach::Badge.for(coach, line: false), distance_km: km, distance_line: km && Areas.distance_line(km, @area), rating: rating)
    end

    def sport_lines(sports)
      sports = sports.select { Sports.key(_1.sport) == @sport } if @sport
      lines = sports.first(SPORTS_SHOWN).map { "#{_1.sport.name}, #{Copy.money(_1.hourly_rate_cents)} an hour" }
      more = sports.size - SPORTS_SHOWN
      more.positive? ? lines + [ "and #{more} more" ] : lines
    end
  end
end
