require "test_helper"

# The packages a coach offers (slice 5, piece B): hours of one sport for one price, how long the
# credit lasts and when the coach is paid. Daniel teaches tennis at S$80 an hour and is not verified.
class CoachPackagesApiTest < ActionDispatch::IntegrationTest
  def body = response.parsed_body
  def error_code = body.dig("error", "code")
  def error_message = body.dig("error", "message")
  def refusal = [ response.status, error_code ]

  setup do
    @daniel = coach_profiles(:daniel)
    @tennis = CoachSport.create!(coach_profile: @daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
  end

  def add(fixture = :daniel, **params)
    post "/api/v1/coach/packages", params: params, headers: auth(fixture), as: :json
  end

  def change(id, **params)
    patch "/api/v1/coach/packages/#{id}", params: params, headers: auth(:daniel), as: :json
  end

  def package(**attributes)
    Package.create!({ coach_profile: @daniel, sport: sports(:tennis), hours: 10, price_cents: 75_000 }.merge(attributes))
  end

  test "a coach with no packages sees their sports, the sizes offered and why Paid upfront is closed" do
    get "/api/v1/coach/packages", headers: auth(:daniel)
    assert_response :ok
    assert_empty body["packages"]
    assert_equal [ { "sport_id" => sports(:tennis).id, "name" => "Tennis", "hourly_rate_cents" => 8000 } ], body["sports"]
    assert_equal [ [ 5, 10, 20 ], 52, false ], body.values_at("hours_choices", "expiry_weeks", "upfront_allowed")
    assert_equal "Paid upfront opens once HiCoach has verified you, or once a student has used every hour of a package.", body["upfront_line"]
    assert_equal "Get the Verified Coach mark", body.dig("get_checked", "title")
  end

  test "adding a package: 52 weeks and Paid per lesson unless said, with its lines ready to show" do
    add(hours: 10, price_cents: 75_000)
    assert_response :created
    assert_matches_example "coach_packages.json", body
    shown = body["packages"].sole
    assert_equal [ "Tennis", 10, 75_000, 52, "per_lesson", "active" ], shown.values_at("sport", "hours", "price_cents", "expiry_weeks", "payout", "status")
    assert_equal "10 hours of tennis", shown["title"]
    assert_equal "S$750 · S$75 an hour, S$5 less than your rate", shown["price_line"]
    assert_equal "Credit lasts 52 weeks · Paid per lesson", shown["terms_line"]
    assert_equal "You receive S$717.50 after the S$32.50 fee (3.6% + S$0.50 + S$0.50 an hour): S$71.75 for each hour a student uses.", shown["receive_line"]

    add(sport_id: sports(:tennis).id, hours: 5, price_cents: 45_000, expiry_weeks: 26)
    assert_response :created
    assert_equal [ "5 hours of tennis", "10 hours of tennis" ], body["packages"].map { _1["title"] }
    assert_equal [ "S$450 · S$90 an hour, S$10 more than your rate", "Credit lasts 26 weeks · Paid per lesson" ],
                 body["packages"].first.values_at("price_line", "terms_line")
  end

  test "the price line beside the rate, and cents that don't divide by the hours" do
    package(hours: 5, price_cents: 40_000)
    package(hours: 10, price_cents: 95_500)
    package(hours: 3, price_cents: 10_000)
    @tennis.update!(hourly_rate_cents: nil)
    package(hours: 4, price_cents: 20_000)

    get "/api/v1/coach/packages", headers: auth(:daniel)
    lines = body["packages"].to_h { [ _1["hours"], _1.values_at("price_line", "receive_line") ] }
    assert_equal "S$100 · S$33.33 an hour", lines[3].first
    assert_equal "S$200 · S$50 an hour", lines[4].first
    assert_equal "You receive S$915.12 after the S$39.88 fee (3.6% + S$0.50 + S$0.50 an hour): about S$91.51 for each hour a student uses.", lines[10].last

    @tennis.update!(hourly_rate_cents: 8000)
    get "/api/v1/coach/packages", headers: auth(:daniel)
    assert_equal "S$400 · S$80 an hour, the same as your rate", body["packages"].find { _1["hours"] == 5 }["price_line"]
  end

  test "what can't be a package" do
    add(hours: 1, price_cents: 5000)
    assert_equal [ 422, "package_hours" ], refusal
    add(hours: 101, price_cents: 500_000)
    assert_equal [ 422, "package_hours" ], refusal
    add(hours: "ten", price_cents: 5000)
    assert_equal [ 422, "package_hours" ], refusal
    add(hours: 10, price_cents: 103)
    assert_equal [ 422, "package_price", "Set a price from S$5.71 to S$10,000." ], [ *refusal, error_message ]
    add(hours: 10, price_cents: 1_000_001)
    assert_equal [ 422, "package_price" ], refusal
    add(hours: 10)
    assert_equal [ 422, "package_price" ], refusal
    add(hours: 10, price_cents: 75_000, expiry_weeks: 3)
    assert_equal [ 422, "package_expiry", "Credit can last from 4 to 104 weeks." ], [ *refusal, error_message ]
    add(hours: 10, price_cents: 75_000, payout: "monthly")
    assert_equal [ 422, "package_payout" ], refusal
    add(hours: 10, price_cents: 75_000, sport_id: SecureRandom.uuid)
    assert_equal [ 422, "package_sport" ], refusal
    assert_equal 0, Package.count

    add(hours: 2, price_cents: 155, expiry_weeks: 104)
    assert_equal [ 422, "package_price", "Set a price from S$1.56 to S$2,000." ], [ *refusal, error_message ]
    add(hours: 2, price_cents: 156, expiry_weeks: 104)
    assert_response :created
    add(hours: 100, price_cents: 10_000_000, expiry_weeks: 4)
    assert_response :created
  end

  test "a coach who teaches two sports says which one the package is for" do
    padel = Sport.create!(name: "Padel")
    CoachSport.create!(coach_profile: @daniel, sport: padel, hourly_rate_cents: 9000)

    add(hours: 10, price_cents: 75_000)
    assert_equal [ 422, "package_sport", "Pick one of the sports you teach." ], [ *refusal, error_message ]
    add(hours: 10, price_cents: 75_000, sport_id: padel.id)
    assert_response :created
    assert_equal [ "10 hours of padel", "S$750 · S$75 an hour, S$15 less than your rate" ], body["packages"].sole.values_at("title", "price_line")
    assert_equal %w[Tennis Padel], body["sports"].map { _1["name"] }
  end

  test "Paid upfront is for a verified coach, or one whose student has used every hour of a package" do
    add(hours: 10, price_cents: 75_000, payout: "upfront")
    assert_equal [ 409, "package_upfront" ], refusal

    batch = give_credit(users(:priya), 120)
    CreditUse.create!(credit_batch: batch, lesson: lessons(:priya_done), minutes: 60, status: "used")
    CreditUse.create!(credit_batch: batch, lesson: lessons(:priya_next_sunday), minutes: 60, status: "reserved")
    add(hours: 10, price_cents: 75_000, payout: "upfront")
    assert_equal [ 409, "package_upfront" ], refusal

    CreditUse.find_by!(lesson: lessons(:priya_next_sunday)).update!(status: "used")
    add(hours: 10, price_cents: 75_000, payout: "upfront")
    assert_response :created
    assert_equal [ true, nil, nil ], body.values_at("upfront_allowed", "upfront_line", "get_checked")
    assert_equal [ "Credit lasts 52 weeks · Paid upfront", "You receive S$717.50 after the S$32.50 fee (3.6% + S$0.50 + S$0.50 an hour), when a student buys it." ],
                 body["packages"].sole.values_at("terms_line", "receive_line")
  end

  test "credit given back for weather doesn't open Paid upfront; being verified does" do
    batch = give_credit(users(:priya), 60, source: "weather")
    CreditUse.create!(credit_batch: batch, lesson: lessons(:priya_done), minutes: 60, status: "used")
    add(hours: 10, price_cents: 75_000, payout: "upfront")
    assert_equal [ 409, "package_upfront" ], refusal

    @daniel.update!(verified_at: Time.current)
    add(hours: 10, price_cents: 75_000, payout: "upfront")
    assert_response :created
    assert Package.sole.upfront?
  end

  test "changing the price, the weeks and the payout; pausing and putting back on offer" do
    mine = package

    change(mine.id, price_cents: 70_000, expiry_weeks: 40)
    assert_response :ok
    assert_equal [ "S$700 · S$70 an hour, S$10 less than your rate", "Credit lasts 40 weeks · Paid per lesson" ],
                 body["packages"].sole.values_at("price_line", "terms_line")

    change(mine.id, status: "paused")
    assert_equal [ 200, "paused" ], [ response.status, body["packages"].sole["status"] ]
    assert_equal 70_000, mine.reload.price_cents
    change(mine.id, status: "active")
    assert_equal "active", body["packages"].sole["status"]

    change(mine.id, status: "deleted")
    assert_equal [ 422, "package_status" ], refusal
    change(mine.id, payout: "upfront")
    assert_equal [ 409, "package_upfront" ], refusal
    change(mine.id, price_cents: 50)
    assert_equal [ 422, "package_price" ], refusal
    change(mine.id, hours: 20)
    assert_equal [ 422, "package_fixed", "A package keeps its sport and its hours. Add another package instead." ], [ *refusal, error_message ]
    change(mine.id, hours: 10, sport_id: sports(:tennis).id, price_cents: 72_000)
    assert_response :ok
    assert_equal [ 10, 72_000, 40, "per_lesson", "active" ], mine.reload.then { [ _1.hours, _1.price_cents, _1.expiry_weeks, _1.payout, _1.status ] }
  end

  test "a package already paid upfront keeps it when something else changes" do
    mine = package(payout: "upfront")
    change(mine.id, price_cents: 70_000, payout: "upfront")
    assert_response :ok
    assert mine.reload.upfront?

    change(mine.id, payout: "per_lesson")
    assert_response :ok
    change(mine.id, payout: "upfront")
    assert_equal [ 409, "package_upfront" ], refusal
  end

  test "deleting a package: it leaves the list, its row stays, and credit bought stays" do
    mine = package
    credit = give_credit(users(:lisa), 600)

    delete "/api/v1/coach/packages/#{mine.id}", headers: auth(:daniel)
    assert_response :ok
    assert_empty body["packages"]
    assert_equal "deleted", mine.reload.status
    assert_equal 600, credit.reload.left_minutes

    assert_same_when_sent_again
    change(mine.id, status: "active")
    assert_equal [ 404, "not_found", "That isn't one of your packages." ], [ *refusal, error_message ]
  end

  test "the preview says what a package would be and writes nothing" do
    get "/api/v1/coach/packages/preview", params: { hours: 10, price_cents: 75_000 }, headers: auth(:daniel)
    assert_response :ok
    assert_matches_example "coach_package_preview.json", body
    assert_equal JSON.parse(Rails.root.join("../docs/api/examples/coach_package_preview.json").read), body
    assert_equal [ "To receive S$750, charge S$784.", 78_400, "Use S$784" ], body.values_at("advice_line", "suggested_cents", "use_label")
    assert_equal 0, Package.count

    # No advice when the price to charge would pass S$1,000 an hour.
    get "/api/v1/coach/packages/preview", params: { hours: 10, price_cents: 990_000 }, headers: auth(:daniel)
    assert_equal [ nil, nil, nil ], body.values_at("advice_line", "suggested_cents", "use_label")

    get "/api/v1/coach/packages/preview", params: { hours: 10, price_cents: 75_000, payout: "upfront" }, headers: auth(:daniel)
    assert_equal [ 409, "package_upfront" ], refusal
    get "/api/v1/coach/packages/preview", params: { hours: 10, price_cents: "lots" }, headers: auth(:daniel)
    assert_equal [ 422, "package_price" ], refusal

    mine = package
    get "/api/v1/coach/packages/preview", params: { id: mine.id, price_cents: 60_000, expiry_weeks: 26 }, headers: auth(:daniel)
    assert_response :ok
    assert_equal [ "S$600 · S$60 an hour, S$20 less than your rate", "Credit lasts 26 weeks · Paid per lesson" ], body.values_at("price_line", "terms_line")
    assert_equal [ 75_000, 52 ], mine.reload.then { [ _1.price_cents, _1.expiry_weeks ] }
    get "/api/v1/coach/packages/preview", params: { id: SecureRandom.uuid, price_cents: 60_000 }, headers: auth(:daniel)
    assert_response :not_found
  end

  test "another coach's package is not found, and a coach can have 20" do
    mine = package
    CoachSport.create!(coach_profile: coach_profiles(:mei), sport: sports(:tennis), hourly_rate_cents: 8000)
    patch "/api/v1/coach/packages/#{mine.id}", params: { price_cents: 100 }, headers: auth(:other_coach), as: :json
    assert_response :not_found
    delete "/api/v1/coach/packages/#{mine.id}", headers: auth(:other_coach)
    assert_response :not_found
    get "/api/v1/coach/packages", headers: auth(:other_coach)
    assert_empty body["packages"]

    19.times { package }
    package(status: "deleted")
    add(hours: 10, price_cents: 75_000)
    assert_equal [ 409, "package_limit", "You have 20 packages. Delete one before adding another." ], [ *refusal, error_message ]
    Package.kept.first.update!(status: "deleted")
    add(hours: 10, price_cents: 75_000)
    assert_response :created
  end

  test "a student can't reach a coach's packages" do
    get "/api/v1/coach/packages", headers: auth(:lisa)
    assert_response :forbidden
  end

  test "the set-up path's Rate and packages step counts the packages on offer" do
    get "/api/v1/coach/setup", headers: auth(:daniel)
    assert_equal [ "S$80 an hour", true ], body["steps"].find { _1["key"] == "rate" }.values_at("line", "done")

    package
    package(status: "paused")
    package(status: "deleted")
    get "/api/v1/coach/setup", headers: auth(:daniel)
    assert_equal "S$80 an hour · 2 packages", body["steps"].find { _1["key"] == "rate" }["line"]

    @tennis.update!(hourly_rate_cents: nil)
    get "/api/v1/coach/setup", headers: auth(:daniel)
    assert_equal [ "What a lesson costs, and packages if you sell them", false ], body["steps"].find { _1["key"] == "rate" }.values_at("line", "done")
  end

  test "stopping a sport deletes its packages, and waits while a student still has credit for it" do
    ben = coach_profiles(:new_coach)
    ben_tennis = CoachSport.create!(coach_profile: ben, sport: sports(:tennis), hourly_rate_cents: 8000)
    bens = Package.create!(coach_profile: ben, sport: sports(:tennis), hours: 10, price_cents: 75_000)
    credit = give_credit(users(:lisa), 60, coach_profile: ben, expires_on: Date.new(2026, 12, 20))

    travel_to(t("2026-12-12 08:45")) { delete "/api/v1/coach/sports/#{ben_tennis.id}", headers: auth(:new_coach) }
    assert_equal [ 409, "sport_has_credit", "Students still have tennis credit with you. You can stop teaching it once that credit is used or has expired." ],
                 [ *refusal, error_message ]
    assert_equal "active", bens.reload.status

    travel_to(t("2026-12-21 08:45")) { delete "/api/v1/coach/sports/#{ben_tennis.id}", headers: auth(:new_coach) }
    assert_response :ok
    assert_equal "deleted", bens.reload.status
    assert_equal 60, credit.reload.minutes
  end

  # Joshua, 20 Dec 2026: a package can be a percentage off the rate times the hours, rounded up to the
  # whole dollar, and it follows the rate.
  test "a package priced as a discount off the rate: the price is worked out and rounded up to the dollar" do
    @tennis.update!(hourly_rate_cents: 8500)
    add(hours: 10, discount_percent: 15)
    assert_response :created
    shown = body["packages"].sole
    assert_equal [ 72_300, 15 ], shown.values_at("price_cents", "discount_percent")
    assert_equal "S$723 · S$72.30 an hour, 15% off your rate", shown["price_line"]
    assert_equal "15% off S$850 (10 hours at your S$85 rate). It follows your rate if you change it.", shown["discount_line"]
    assert_equal "You receive S$691.47 after the S$31.53 fee (3.6% + S$0.50 + S$0.50 an hour): about S$69.14 for each hour a student uses.",
                 shown["receive_line"]
  end

  test "the preview of a discount gives the price it makes, and no suggested price" do
    get "/api/v1/coach/packages/preview", params: { hours: 10, discount_percent: 10 }, headers: auth(:daniel)
    assert_response :ok
    assert_equal [ 72_000, 10, nil, nil ], body.values_at("price_cents", "discount_percent", "advice_line", "suggested_cents")
    assert_equal "You receive S$688.58 after the S$31.42 fee (3.6% + S$0.50 + S$0.50 an hour): about S$68.85 for each hour a student uses.",
                 body["receive_line"]

    get "/api/v1/coach/packages/preview", params: { hours: 10, price_cents: 72_000 }, headers: auth(:daniel)
    assert_equal [ 72_000, nil, nil ], body.values_at("price_cents", "discount_percent", "discount_line")
  end

  test "a typed price ends the discount, and a discount replaces a typed price" do
    id = package(discount_percent: 10, price_cents: 72_000).id
    change(id, price_cents: 70_000)
    assert_response :ok
    assert_equal [ 70_000, nil ], body["packages"].sole.values_at("price_cents", "discount_percent")

    change(id, discount_percent: 25)
    assert_equal [ 60_000, 25 ], body["packages"].sole.values_at("price_cents", "discount_percent")

    change(id, expiry_weeks: 26)
    assert_equal [ 60_000, 25, 26 ], body["packages"].sole.values_at("price_cents", "discount_percent", "expiry_weeks")
  end

  test "what can't be a discount" do
    [ 0, 100, "ten", 12.5 ].each do |percent|
      add(hours: 10, discount_percent: percent)
      assert_equal [ 422, "package_discount" ], refusal, percent.inspect
    end
    @tennis.update!(hourly_rate_cents: 104)
    add(hours: 10, discount_percent: 70)
    assert_equal [ 422, "package_price", "That discount leaves less than the package's S$5.71 fee. Choose a smaller discount." ],
                 [ *refusal, error_message ]
    @tennis.update!(hourly_rate_cents: nil)
    add(hours: 10, discount_percent: 10)
    assert_equal [ 409, "package_discount_rate", "Set your hourly rate for this sport first." ], [ *refusal, error_message ]
    assert_empty Package.where(coach_profile: @daniel)
  end

  test "a new rate reprices the packages priced as a discount, and leaves typed prices alone" do
    discounted = package(discount_percent: 10, price_cents: 72_000)
    typed = package(price_cents: 70_000)
    padel = Sport.create!(name: "Padel")
    CoachSport.create!(coach_profile: @daniel, sport: padel, hourly_rate_cents: 6000)
    other_sport = Package.create!(coach_profile: @daniel, sport: padel, hours: 10, price_cents: 54_000, discount_percent: 10)

    travel_to(t("2026-12-12 08:45")) do
      patch "/api/v1/coach/sports/#{@tennis.id}", params: { hourly_rate_cents: 11_000, applies_to: "new_bookings" }, headers: auth(:daniel), as: :json
    end
    assert_response :ok
    assert_equal [ 99_000, 70_000, 54_000 ], [ discounted, typed, other_sport ].map { _1.reload.price_cents }
    assert_includes body["lines"], "Your package priced as a discount off your rate follows it."
  end

  test "a discounted package is saved at the price the summary showed, or not, also a new one" do
    id = package.id
    preview = lambda do |**given|
      get "/api/v1/coach/packages/preview", params: { discount_percent: 10, **given }, headers: auth(:daniel)
      body["shown"]
    end
    old = preview.call(id: id)
    @daniel.coach_sports.find_by!(sport: sports(:tennis)).update!(hourly_rate_cents: 12_000)
    [ -> { change(id, discount_percent: 10, shown: old) }, -> { add(hours: 10, discount_percent: 10, shown: old) } ].each do |press|
      assert_no_difference(-> { Package.where.not(discount_percent: nil).count }) { press.call }
      assert_equal [ 409, "shown_changed", "Your rate has changed, so this package has another price and isn't saved yet. Check it and press again." ],
                   [ *refusal, error_message ]
    end
    # What has nothing to do with the price goes on.
    change(id, expiry_weeks: 30, shown: old)
    assert_response :ok

    change(id, discount_percent: 10, shown: preview.call(id: id))
    assert_response :ok
    assert_equal 108_000, Package.find(id).price_cents
  end
end
