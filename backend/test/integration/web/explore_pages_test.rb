require "test_helper"
require Rails.root.join("test/support/explore_world")
require Rails.root.join("test/support/review_world")

# Find a coach in a browser, hicoach.app/explore (spec, "Find a coach, 14 Dec 2026"). The fixture coaches have
# no rate, so only the coaches a test makes are listed.
class WebExplorePagesTest < ActionDispatch::IntegrationTest
  include ExploreWorld
  include ReviewWorld

  setup { travel_to(t("2026-12-14 10:00")) }

  def cards = css_select("li.web-explore-card")
  def names = css_select("li.web-explore-card .web-explore-link").map(&:text)

  def closed_to_search?
    [ response.headers["X-Robots-Tag"], css_select("meta[name=robots]").map { _1["content"] } ] == [ "noindex, nofollow", [ "noindex, nofollow" ] ]
  end

  # Joshua, 21 Dec 2026: search engines may list Find a coach and the booking pages.
  test "search engines may list Find a coach and the booking page of a coach who is in it, and no other page" do
    ada = make_coach("Ada Low", rates: { "Tennis" => 8000 })
    { "/explore" => "https://hicoach.app/explore", "/explore?sport=tennis" => "https://hicoach.app/explore",
      "/ada-low" => "https://hicoach.app/ada-low", "/ada-low?length=90" => "https://hicoach.app/ada-low" }.each do |path, plain|
      get path
      assert_response :ok
      assert_nil response.headers["X-Robots-Tag"], path
      assert_select "meta[name=robots]", 0
      assert_select "link[rel=canonical][href=?]", plain
      assert_select "meta[property='og:url'][content=?]", plain
      assert_equal css_select("meta[property='og:description']").sole["content"], css_select("meta[name=description]").sole["content"]
    end
    %w[/ada-low/reviews /ada-low/packages].each do |path|
      get path
      assert closed_to_search?, path
      assert_select "meta[name=description], meta[property='og:url']", 0
    end

    ada.update!(in_find_a_coach: false)
    get "/ada-low"
    assert closed_to_search?, "a coach who took themselves out of Find a coach"
    ada.update!(in_find_a_coach: true)
    ada.user.update!(switched_off_at: Time.current)
    get "/ada-low"
    assert closed_to_search?, "a switched-off coach"
  end

  test "the test site, with its made-up coaches, stays out of search engines" do
    make_coach("Ada Low", rates: { "Tennis" => 8000 })
    WebAddress.stub(:base, "https://test.example") do
      %w[/explore /ada-low].each do |path|
        get path
        assert closed_to_search?, path
      end
    end
  end

  test "signed out, the page lists the coaches who can be booked, each card opening the booking page" do
    make_coach("Ada Low", rates: { "Tennis" => 8000, "Pickleball" => 6000 }, tags: %w[kid_friendly balls_provided], verified: true)
    make_coach("Ben Ong", rates: { "Tennis" => 7000 })
    make_coach("No Hours", hours: false)

    get "/explore"
    assert_response :ok
    assert_select "title", "Find a coach · HiCoach"
    assert_select "main h1", "Find a coach"
    assert_equal [ "Ada Low", "Ben Ong" ], names, "the verified coach first, and no coach who can't be booked"

    ada = cards.first
    assert_select ada, "a.web-explore-link[href=?]", "/ada-low?from=%2Fexplore", "Ada Low"
    assert_select ada, ".web-explore-verified span[aria-hidden=true]", "Verified Coach"
    assert_select ada, ".web-explore-verified .web-sr", "Verified coach"
    assert_select ada, ".web-explore-seal.is-outline", 0
    assert_equal [ "Pickleball, S$60 an hour", "Tennis, S$80 an hour" ], css_select(ada, ".web-explore-line").map(&:text)
    assert_equal [ "Balls provided", "Kid-friendly" ], css_select(ada, ".web-explore-tags li").map(&:text)
    assert_select ada, ".web-explore-distance", 0
    assert_select cards.last, ".web-explore-verified", 0

    get "/ada-low"
    assert_response :ok, "the card's address is the booking page"
  end

  test "a coach's page goes back to Find a coach with its filters, also after signing in there; from Home, to Home" do
    make_coach("Ada Low", tags: %w[kid_friendly])
    make_coach("Ben Ong")
    find = "/explore?sport=tennis&tags=kid_friendly"
    get find
    get css_select("a.web-explore-link").sole["href"]
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/ada-low" }
    follow_redirect!
    assert_select "a.web-head-back[href=?]", find, "Find a coach"
    get "/ada-low?length=90"
    assert_select "a.web-head-back[href=?]", find, "Find a coach"
    get "/ben-ong"
    assert_select "a.web-head-back[href='/home']", "Home"

    get "/home"
    get "/ada-low"
    assert_select "a.web-head-back[href='/home']", "Home"
    # Only Find a coach's own address is taken.
    [ "https://example.com", "//example.com/explore", "/explorer", "/account" ].each do |from|
      get "/ada-low", params: { from: from }
      assert_select "a.web-head-back[href='/home']", "Home"
    end
  end

  test "signed in, the same page, with no tab marked" do
    make_coach("Ada Low")
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/explore" }
    assert_redirected_to "/explore"
    follow_redirect!
    assert_response :ok
    assert_equal [ "Ada Low" ], names
    assert_select "nav.web-tabs a[aria-current]", 0
  end

  test "the sport in the address keeps the coaches with a rate for it, and only then shows the tags" do
    make_coach("Ada Low", rates: { "Tennis" => 8000, "Pickleball" => 6000 })
    make_coach("Ben Ong")

    get "/explore"
    assert_select "input[name=sport][value=''][checked]"
    assert_equal [ "Tennis", "Pickleball" ], css_select("input[name=sport]:not([value=''])").map { _1.parent.at_css("span").text },
                 "the sports with most coaches first"
    assert_select "fieldset[hidden][disabled] input[name=tags]", 5

    get "/explore?sport=pickleball"
    assert_equal [ "Ada Low" ], names
    assert_equal [ "Pickleball, S$60 an hour" ], css_select(".web-explore-line").map(&:text)
    assert_select "input[name=sport][value=pickleball][checked]"
    assert_select "fieldset:not([hidden]) input[name=tags]", 5
  end

  test "the tags in the address keep the coaches with every one of them" do
    make_coach("Kid And Balls", tags: %w[kid_friendly balls_provided])
    make_coach("Kid Only", tags: %w[kid_friendly])
    make_coach("Bare")

    get "/explore?sport=tennis&tags=kid_friendly"
    assert_equal [ "Kid And Balls", "Kid Only" ], names.sort
    get "/explore?sport=tennis&tags=kid_friendly&tags=balls_provided"
    assert_equal [ "Kid And Balls" ], names
    assert_select "input[name=tags][value=kid_friendly][checked]"
    assert_select "input[name=tags][value=balls_provided][checked]"
    assert_select "input[name=tags][value=court_provided]:not([checked])"
  end

  test "the area in the address puts the nearest first, and only then do cards give a distance" do
    make_coach("Kallang Coach", place: :kallang)
    make_coach("Farrer Coach", place: :farrer, verified: true)
    make_coach("Nowhere Coach")

    get "/explore?area=geylang"
    assert_equal [ "Kallang Coach", "Farrer Coach", "Nowhere Coach" ], names
    assert_equal [ "About 2 km from Geylang", "About 5 km from Geylang" ], css_select(".web-explore-distance").map { _1.text.strip }
    assert_select "select[name=area] option[value=geylang][selected]"
    assert_select "select[name=area] option:first-child[value='']", "Anywhere in Singapore"

    get "/explore"
    assert_select ".web-explore-distance", 0
  end

  test "values that aren't on the page's lists are left out, not an error" do
    make_coach("Ada Low", tags: %w[kid_friendly])
    make_coach("Ben Ong")

    [ "/explore?sport=squash&tags=no_such_tag&area=atlantis&page=junk", "/explore?tags=court_provided",
      "/explore?sport%5B%5D=tennis&area%5B%5D=bedok&page%5B%5D=2", "/explore?sport=&area=&tags=",
      "/explore?sport=tennis&#{'a=1&' * 5000}" ].each do |path|
      get path
      assert_response :ok, path
      assert_equal 2, names.size, "#{path}: every coach, as with no filters"
      assert_select "input[name=sport][value=''][checked]"
      assert_select ".web-explore-distance", 0
    end

    get "/explore?sport=tennis&tags=no_such_tag&tags=kid_friendly"
    assert_equal [ "Ada Low" ], names, "an unknown tag beside a known one is left out"

    get "/explore?sport=tennis&page=99999999999999999999"
    assert_redirected_to "/explore?sport=tennis", "a page number too big to be real is past the last page"
  end

  test "a coach at 5 penalty points isn't on the page" do
    make_coach("Ada Low")
    give_points(make_coach("Pointy Coach"), 5)

    get "/explore"
    assert_equal [ "Ada Low" ], names
    get "/pointy-coach"
    assert_response :ok, "the coach's own page still opens for the students they have"
  end

  # Slice 11, piece 5: the rating under the name, of the reviews that show; the order doesn't change with it.
  test "each card has its rating line, read out in words, or No reviews yet" do
    ada = make_coach("Ada Low", verified: true)
    ben = make_coach("Ben Ong")
    make_review(ben, stars: 5)
    make_review(ben, stars: 4)
    make_review(ben, stars: 1).update!(hidden_at: Time.current, hidden_by: users(:marcus), hidden_reason: "Abuse")
    make_review(ada, stars: 2).author.update_columns(switched_off_at: Time.current)

    get "/explore"
    assert_equal [ "Ada Low", "Ben Ong" ], names, "the verified coach still first, whatever the ratings"
    assert_select cards.first, "p.web-rating.web-rating-none", "No reviews yet"
    assert_select cards.first, "p.web-rating .web-icon", 0
    assert_select cards.last, "p.web-rating span[aria-hidden=true]", "4.5 (2 reviews)"
    assert_select cards.last, "p.web-rating .web-sr", "Rated 4.5 out of 5 from 2 reviews"
  end

  test "Show more coaches opens the next 20 with the same filters" do
    25.times { make_coach("Coach #{format('%02d', _1)}", place: :kallang) }

    get "/explore?sport=tennis&area=geylang"
    assert_equal 20, cards.size
    more = css_select("a.web-explore-more").sole
    assert_equal "Show more coaches", more.text.strip
    assert_equal "/explore?sport=tennis&area=geylang&page=2", more["href"]
    first = names

    get more["href"]
    assert_equal 5, cards.size
    assert_empty names & first, "the next page brings coaches not shown yet"
    assert_select "a.web-explore-more", 0

    get "/explore?sport=tennis&area=geylang&page=9"
    assert_redirected_to "/explore?sport=tennis&area=geylang", "an old link past the last page opens the first"
  end

  test "the heart and the coach's page opened from a later page come back to that page, whose Show more keeps every filter" do
    41.times { make_coach("Coach #{format('%02d', _1)}", tags: %w[kid_friendly balls_provided]) }
    find = "/explore?sport=tennis&tags=balls_provided&tags=kid_friendly&area=geylang"
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: find }
    follow_redirect!
    get css_select("a.web-explore-more").sole["href"]
    assert_equal 20, cards.size
    assert_select "a.web-explore-more[href=?]", "#{find}&page=3"
    assert_equal [ "#{find}&page=2" ], css_select("form.web-heart-form input[name=return_to]").map { _1["value"] }.uniq
    get css_select("a.web-explore-link").first["href"]
    assert_select "a.web-head-back[href=?]", "#{find}&page=2", "Find a coach"

    get "#{find}&page=3"
    assert_equal 1, cards.size, "the last page, of one coach"
  end

  test "with nothing found, the page says so and its button clears the tags, keeping the sport and the area" do
    make_coach("Ada Low", tags: %w[kid_friendly])

    get "/explore?sport=tennis&tags=kid_friendly&tags=court_provided&area=tampines"
    assert_response :ok
    assert_empty cards
    assert_select ".web-explore-none p", "No coaches match. Try fewer tags."
    assert_select ".web-explore-none a.web-button[href=?]", "/explore?sport=tennis&area=tampines#explore-coaches", "Clear the tags"

    get css_select(".web-explore-none a").sole["href"]
    assert_equal [ "Ada Low" ], names
  end

  test "with no coach listed at all, the page says so with no button" do
    get "/explore"
    assert_response :ok
    assert_select ".web-explore-none p", "No coaches are in Find a coach yet. If you have a coach, open the link to their booking page."
    assert_select ".web-explore-none a", 0
  end

  test "the live banner shows at the top, its image read out by its words, opening its page on hicoach.app" do
    get "/explore"
    assert_select ".web-explore-banner", 0

    Banner.create!(image_key: "banners/december.png", alt_text: "20% off your first package", link_path: "/explore?sport=tennis",
                   starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 31))
    get "/explore"
    assert_select "a.web-explore-banner[href=?] img[alt=?]", "#{WebAddress.base}/explore?sport=tennis", "20% off your first package"
    assert_select ".web-explore-banner img[src*=?]", "banners/december.png"

    Banner.update_all(link_path: nil)
    get "/explore"
    assert_select "a.web-explore-banner", 0
    assert_select "div.web-explore-banner img[alt=?]", "20% off your first package"
  end

  # Slice 11, piece 9.
  test "Group classes under the coaches: the Anyone classes of the sport picked, each row opening its class page" do
    ada = make_coach("Ada Low", rates: { "Tennis" => 8000, "Padel" => 5000, "Pickleball" => 6000 })
    tennis = make_class(ada, "Beginners' clinic")
    make_class(ada, "Padel clinic", sport: "Padel")
    make_class(ada, "Link only", listed: false)

    get "/explore?sport=tennis"
    assert_response :ok
    section = css_select("section.web-explore-classes").sole
    assert_select section, "h2", "Group classes"
    assert_select "a[href='#explore-classes']", "See group classes"
    row = css_select(section, "a.web-book-class").sole
    assert_equal "/g/#{tennis.shared_code}", row["href"]
    assert_equal [ "Wed 16 Dec, 8:00 am · 1 h", "Beginners' clinic", "With Ada Low", "Kallang Tennis Centre", "2 of 2 places left",
                   "Each student pays S$90 with 1 in the class or S$60 with 2." ], row.css("span").map(&:text)
    assert_operator response.body.index("explore-coaches"), :<, response.body.index("explore-classes"), "under the coaches"

    get "/explore?sport=pickleball"
    assert_select "section.web-explore-classes .web-empty-text", "None to join yet."
    assert_select "a[href='#explore-classes']", 0

    make_coach("Coach 21")
    20.times { make_coach("Coach #{format('%02d', _1)}") }
    get "/explore?page=2"
    assert_select "section.web-explore-classes", 0, "the classes are on the first page only"
  end

  test "with an area, the group classes are the nearest first and say how far; one that needs something first says what" do
    ada = make_coach("Ada Low")
    put_class_at(make_class(ada, "Farrer clinic", days: 1), :farrer)
    put_class_at(make_class(ada, "Kallang clinic", days: 2, prerequisite: "Can hit 10 rallies in a row"), :kallang)
    titles = -> { css_select("section.web-explore-classes .web-past-title").map(&:text) }

    get "/explore?area=geylang"
    assert_equal [ "Kallang clinic", "Farrer clinic" ], titles.call
    assert_equal [ "About 2 km from Geylang", "What you need first: Can hit 10 rallies in a row" ],
                 css_select("section.web-explore-classes a").first.css(".web-past-line").map(&:text) & [ "About 2 km from Geylang", "What you need first: Can hit 10 rallies in a row" ]
    get "/explore"
    assert_equal [ "Farrer clinic", "Kallang clinic" ], titles.call
    assert_no_match(/km from/, response.body)
  end

  test "too many requests from one address answer with the slow-down page" do
    store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
      120.times { get "/explore" }
      assert_response :ok
      get "/explore"
    end
    assert_response :too_many_requests
    assert_select "h1", "Try again in a minute"
  end

  # A phone network puts many people behind one address.
  test "someone signed in isn't held up by the others at their address, and has a limit of their own" do
    store = ActiveSupport::Cache::MemoryStore.new
    users(:lisa).update!(password: "correct-horse", whatsapp_number: "+6591234567")
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
    assert_redirected_to "/home"
    stranger = open_session
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
      121.times { stranger.get "/explore" }
      assert_equal 429, stranger.response.status
      Web::BaseController::REQUESTS_A_MINUTE.times { get "/explore" }
      assert_response :ok
      get "/explore"
      assert_response :too_many_requests
    end
  end

  test "forty people behind one address can open Home, the sign-in, Find a coach and coaches' links in the same minute" do
    store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
      %w[/home /account /explore /l/none /p/none].each do |page|
        40.times { get page }
        assert_not_equal 429, response.status, page
      end
    end
  end

  test "one home's IPv6 addresses count as one, and the home next door isn't held up" do
    store = ActiveSupport::Cache::MemoryStore.new
    from = ->(address) { get "/explore", env: { "REMOTE_ADDR" => address } }
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
      120.times { from.("2001:db8:1:1::#{(_1 + 1).to_s(16)}") }
      assert_response :ok
      from.("2001:db8:1:1::ffff")
      assert_response :too_many_requests
      from.("2001:db8:1:2::1")
      assert_response :ok
    end
  end
end
