require "test_helper"
require Rails.root.join("test/support/explore_world")
require Rails.root.join("test/support/review_world")

# Find a coach in the app (slice 11, piece 8): GET /api/v1/student/explore, hicoach.app/explore's list as JSON
# for the signed-in login. The fixture coaches have no rate, so only the coaches a test makes are listed.
class StudentExploreApiTest < ActionDispatch::IntegrationTest
  include ExploreWorld
  include ReviewWorld

  PATH = "/api/v1/student/explore".freeze

  setup { travel_to(t("2026-12-14 10:00")) }

  def body = response.parsed_body
  def names(list = "coaches") = body[list].map { _1["name"] }
  def lisa = users(:lisa)

  test "signed in, the screen's words, sports, areas and the listed coaches as cards" do
    ada = make_coach("Ada Low", rates: { "Tennis" => 8000, "Pickleball" => 6000 }, tags: %w[kid_friendly balls_provided], verified: true)
    make_coach("Ben Ong", rates: { "Tennis" => 7000 })
    make_coach("No Hours", hours: false)
    make_review(ada, stars: 5)

    get PATH, headers: auth(:lisa)
    assert_response :ok
    assert_equal [ "Find a coach", "Pick a sport and your area. Open a coach to see their free times and book a lesson." ], body.values_at("title", "line")
    assert_equal [ [ nil, "Any sport" ], [ "tennis", "Tennis" ], [ "pickleball", "Pickleball" ] ], body["sports"].map(&:values)
    assert_nil body["sport"]
    assert_equal [], body["tags"], "the tags show once a sport is picked"
    assert_equal({ "key" => nil, "name" => "Anywhere in Singapore" }, body["areas"].first)
    assert_equal Explore::Areas::LIST.size + 1, body["areas"].size
    assert_equal [ "Ada Low", "Ben Ong" ], names, "the verified coach first, and no coach who can't be booked"

    card = body["coaches"].first
    assert_equal({ "label" => "Verified Coach", "spoken" => "Verified coach", "seal" => true }, card["badge"])
    assert_equal [ "5.0 (1 review)", "Rated 5.0 out of 5 from 1 review" ], card["rating"].values_at("line", "spoken")
    assert_equal [ "Pickleball, S$60 an hour", "Tennis, S$80 an hour" ], card["sport_lines"]
    assert_equal [ "Balls Provided", "Kid-Friendly" ], card["tags"]
    assert_nil card["distance_line"]
    assert_equal [ false, "Add Ada Low to your favourites" ], card.values_at("favourite", "heart_label")
    assert_equal [ "ada-low", nil ], [ card["slug"], body["coaches"].last["badge"] ]
    assert_equal [ 1, nil, nil ], body.values_at("page", "next_page", "empty")
  end

  test "the sport keeps the coaches with a rate for it and shows the tags; every ticked tag narrows" do
    make_coach("Kid And Balls", tags: %w[kid_friendly balls_provided])
    make_coach("Kid Only", tags: %w[kid_friendly])
    make_coach("Picks", rates: { "Pickleball" => 6000 }, tags: %w[kid_friendly balls_provided])
    headers = auth(:lisa)

    get PATH, params: { sport: "pickleball" }, headers: headers
    assert_equal [ "pickleball", [ "Picks" ] ], [ body["sport"], names ]
    assert_equal CoachProfile::TAGS.values, body["tags"].map { _1["label"] }
    assert body["tags"].none? { _1["picked"] }

    get PATH, params: { sport: "tennis", tags: %w[kid_friendly] }, headers: headers
    assert_equal [ "Kid And Balls", "Kid Only" ], names.sort
    get "#{PATH}?sport=tennis&tags[]=kid_friendly&tags[]=balls_provided", headers: headers
    assert_equal [ "Kid And Balls" ], names
    assert_equal %w[balls_provided kid_friendly], body["tags"].select { _1["picked"] }.map { _1["key"] }

    get PATH, params: { tags: %w[kid_friendly] }, headers: headers
    assert_equal 3, names.size, "tags without a sport are left out, as on hicoach.app"
  end

  test "the area puts the nearest first with a distance line; unknown values are left out" do
    make_coach("Kallang Coach", place: :kallang)
    make_coach("Farrer Coach", place: :farrer, verified: true)
    make_coach("Nowhere Coach")
    headers = auth(:lisa)

    get PATH, params: { area: "geylang" }, headers: headers
    assert_equal "geylang", body["area"]
    assert_equal [ "Kallang Coach", "Farrer Coach", "Nowhere Coach" ], names
    assert_equal [ "About 2 km from Geylang", "About 5 km from Geylang", nil ], body["coaches"].map { _1["distance_line"] }

    get PATH, params: { sport: "squash", tags: "no_such_tag", area: "atlantis", page: "junk" }, headers: headers
    assert_response :ok
    assert_equal [ nil, nil, 1, 3 ], [ *body.values_at("sport", "area", "page"), names.size ]

    [ "page[]=2", "page[a]=2" ].each do |query|
      get "#{PATH}?#{query}", headers: headers
      assert_response :ok, query
      assert_equal 1, body["page"], query
    end
  end

  test "20 coaches a page, with next_page while there are more, and the favourites only on the first" do
    25.times { make_coach("Coach #{format('%02d', _1)}", place: :kallang) }
    Favourites::Add.call(user: lisa, coach: CoachProfile.joins(:user).find_by(users: { name: "Coach 03" }))
    headers = auth(:lisa)

    get PATH, params: { area: "geylang" }, headers: headers
    assert_equal [ 20, 1, 2, "Show more coaches" ], [ names.size, *body.values_at("page", "next_page", "more_label") ]
    assert_equal [ "Coach 03" ], names("favourites")
    first = names

    get PATH, params: { area: "geylang", page: 2 }, headers: headers
    assert_equal [ 5, 2, nil ], [ names.size, *body.values_at("page", "next_page") ]
    assert_empty names & first, "the next page brings coaches not shown yet"
    assert_equal [], body["favourites"]
  end

  test "Your favourites: the login's own, every one that can be booked, whatever the filters, with its heart" do
    ada = make_coach("Ada Low", rates: { "Pickleball" => 6000 }, place: :kallang)
    ben = make_coach("Ben Ong")
    cara = make_coach("Cara Lim")
    Favourites::Add.call(user: lisa, coach: ada)
    Favourites::Add.call(user: users(:marcus), coach: ben)
    Favourites::Add.call(user: lisa, coach: cara)
    give_points(cara, 5)

    get PATH, params: { sport: "tennis", area: "geylang" }, headers: auth(:lisa)
    assert_equal "Your favourites", body["favourites_heading"]
    assert_equal [ "Ada Low", "Cara Lim" ], names("favourites"), "Lisa's, not Marcus's, also one hidden for points"
    assert_equal [ "About 2 km from Geylang", nil ], body["favourites"].map { _1["distance_line"] }
    assert_equal [ [ true, "Remove Ada Low from your favourites" ] ], body["favourites"].first(1).map { _1.values_at("favourite", "heart_label") }
    assert_equal [ "Ben Ong" ], names
    assert_equal false, body["coaches"].first["favourite"], "Marcus's favourite is no heart of Lisa's"

    users(:marcus).update!(password: "correct-horse")
    get PATH, headers: auth(:marcus)
    assert_equal [ "Ben Ong" ], names("favourites")
  end

  test "with nothing found: the line, and the way to clear the tags only when tags are ticked" do
    headers = auth(:lisa)
    get PATH, headers: headers
    assert_equal({ "line" => "No coaches are in Find a coach yet. If you have a coach, open the link to their booking page.",
                   "clear_tags_label" => nil }, body["empty"])

    make_coach("Bare")
    get PATH, params: { sport: "tennis", tags: %w[court_provided] }, headers: headers
    assert_equal [], body["coaches"]
    assert_equal({ "line" => "No coaches match. Try fewer tags or another area.", "clear_tags_label" => "Clear the tags" }, body["empty"])
  end

  test "a coach signed in sees the list, as on hicoach.app, with no heart on their own card" do
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    make_coach("Ada Low")

    get PATH, headers: auth(:daniel)
    assert_response :ok
    own, other = body["coaches"].partition { _1["slug"] == "daniel-reyes" }.map(&:sole)
    assert_equal [ nil, nil ], own.values_at("favourite", "heart_label")
    assert_equal [ false, "Add Ada Low to your favourites" ], other.values_at("favourite", "heart_label")
  end

  # Slice 11, piece 9.
  test "the Anyone classes of the sport picked, nearest the area first, with the class page's address" do
    ada = make_coach("Ada Low")
    far = make_class(ada, "Far clinic", days: 1)
    put_class_at(far, :farrer)
    put_class_at(make_class(ada, "Near clinic", days: 3), :kallang)

    get PATH, params: { area: "kallang" }, headers: auth(:lisa)
    assert_response :ok
    assert_equal [ "Group classes", "No group classes to join yet." ], body.values_at("classes_heading", "classes_empty")
    assert_equal [ "Near clinic", "Far clinic" ], body["classes"].map { _1["title"] }
    row = body["classes"].last
    assert_equal [ "Tue 15 Dec, 8:00 am · 1 h", "With Ada Low", "Kallang Tennis Centre", "2 of 2 places left", nil ],
                 row.values_at("when_line", "coach_line", "location_name", "places_line", "first_line")
    assert_match(/ from Kallang\z/, row["distance_line"])
    assert_equal "#{WebAddress.url('g/')}#{far.shared_code}", row["web_url"]

    get PATH, params: { page: 2 }, headers: auth(:lisa)
    assert_equal [], body["classes"], "the classes come with the first page only"
  end

  test "signed out is 401, and a switched-off account's token opens nothing" do
    get PATH
    assert_response :unauthorized

    headers = auth(:lisa)
    lisa.update_columns(switched_off_at: Time.current)
    get PATH, headers: headers
    assert_response :unauthorized
    assert_equal "account_switched_off", body.dig("error", "code")
  end

  test "the live banner, with its image's words and its page; null while none is live" do
    get PATH, headers: auth(:lisa)
    assert_nil body["banner"]

    Banner.create!(image_key: "banners/december.png", alt_text: "20% off your first package", link_path: "/explore",
                   starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 14))
    get PATH, headers: auth(:lisa)
    assert_equal [ "20% off your first package", "#{WebAddress.base}/explore" ], body["banner"].values_at("alt_text", "link_url")
    assert_match "banners/december.png", body["banner"]["image_url"]
  end

  test "the answer matches the example in docs/api" do
    Banner.create!(image_key: "banners/december.png", alt_text: "20% off your first package", link_path: "/explore",
                   starts_on: Date.new(2026, 12, 1), ends_on: Date.new(2026, 12, 31))
    ada = make_coach("Ada Low", rates: { "Tennis" => 8000, "Pickleball" => 6000 }, tags: %w[kid_friendly], verified: true, place: :kallang)
    make_coach("Ben Ong", tags: %w[kid_friendly])
    22.times { make_coach("Coach #{format('%02d', _1)}", tags: %w[kid_friendly]) }
    make_review(ada)
    Favourites::Add.call(user: lisa, coach: ada)
    put_class_at(make_class(ada, "Beginners' clinic", prerequisite: "Can hit 10 rallies in a row"), :kallang)

    get PATH, params: { sport: "tennis", tags: %w[kid_friendly], area: "tampines" }, headers: auth(:lisa)
    assert_response :ok
    assert_matches_example "student_explore.json", body
  end
end
