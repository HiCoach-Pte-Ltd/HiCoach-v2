module Web
  # Find a coach, hicoach.app/explore (spec, "Find a coach, 14 Dec 2026"): the listed coaches as cards, open
  # signed out. The filters are in the address, so the back button and a shared link keep them:
  # /explore?sport=tennis&tags=kid_friendly&tags=balls_provided&area=tampines&page=2. A value that isn't on
  # the page's lists is left out, never an error. Who is listed, the order and every line of a card are
  # Explore::Search's.
  class ExploreController < BaseController
    # Not one of the four tabs: none is marked.
    self.tab = nil
    # So the list can't be read in bulk.
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    helper_method :explore_path

    # GET /explore
    def show
      now = Time.current
      coaches = ::Explore::Listed.coaches(now: now)
      @sports = ::Explore::Sports.call(now: now, coaches: coaches)
      @sport = @sports.find { _1.key == first_value("sport") }
      # The tags narrow only once a sport is picked (spec, "Student web app").
      @tags = @sport ? CoachProfile::TAGS.keys & all_values("tags") : []
      @area = ::Explore::Areas.find(first_value("area"))
      @result = ::Explore::Search.call(sport: @sport&.key, tags: @tags, area: @area&.key, page: first_value("page"), now: now, coaches: coaches)
      # A page past the last (an old link): the first page with the same filters.
      return redirect_to(explore_path) if @result.cards.empty? && @result.page > 1

      @more_path = explore_path(page: @result.page + 1) if @result.more
      # The hearts, and "Your favourites" above the list on its first page (slice 11, piece 7): every favourite
      # that can be booked, whatever the sport and tags, with the distance from the area picked.
      @favourite_ids = ::Favourites.coach_ids(current_user)
      # A coach signed in sees no heart on their own card, as on their own booking page.
      @own_coach_id = current_user&.coach_profile&.id
      @favourites = @result.page == 1 ? ::Explore::Search.cards(::Favourites::For.coaches(current_user), area: @area&.key, now: now) : []
      @return_to = explore_path(page: (@result.page if @result.page > 1))
      # "Group classes" under the coaches, on the first page only (slice 11, piece 9).
      @classes = ::Explore::Classes.call(current_user, sport: @sport&.key, area: @area&.key, now: now, coaches: coaches) if @result.page == 1
      @banner = ::Explore::Banner.call(now: now)
      open_to_search("explore")
    end

    private

    # The page's address with these filters; tags: [] leaves them out (the empty list's "Clear the tags").
    def explore_path(tags: @tags, page: nil)
      query = { "sport" => @sport&.key, "tags" => tags, "area" => @area&.key, "page" => page }.compact_blank
      query.empty? ? "/explore" : "/explore?#{Rack::Utils.build_query(query)}"
    end

    # The address as sent: tags=a&tags=b is two tags (Rails' params would keep only the last). Rails has
    # already answered 400 to an address it can't read (a broken %-code); one with more parts than Rack reads
    # counts as no filters.
    def query
      @query ||= Rack::Utils.parse_query(request.query_string)
    rescue Rack::QueryParser::QueryLimitError
      @query = {}
    end
    def all_values(name) = Array(query[name]).grep(String)
    def first_value(name) = all_values(name).first
  end
end
