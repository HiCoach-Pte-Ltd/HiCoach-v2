require "test_helper"
require_relative "admin_test_helper"

# HiCoach's list of sports (spec, "Coach set-up, 7 Dec 2026"): rename a sport, or merge one into
# another, moving everything on it.
class AdminSportsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { @sam = sign_in_staff }

  test "the list shows each sport with its number of coaches" do
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis))
    get "/admin/sports"
    assert_response :ok
    assert_includes response.body, "Tennis"
  end

  test "with no sport yet, the page says so in place of an empty table" do
    Sport.stub(:order, Sport.none) { get "/admin/sports" }
    assert_select ".admin-empty", "No sports yet. One is listed here once a coach adds it."
    assert_select ".admin-table", 0
  end

  test "renaming a sport; a name another sport has is refused" do
    paddle = Sport.create!(name: "Paddle")
    patch "/admin/sports/#{paddle.id}", params: { name: "Padel" }
    assert_equal "Paddle is now Padel.", flash[:notice]
    assert_equal "Padel", paddle.reload.name

    patch "/admin/sports/#{paddle.id}", params: { name: "tennis" }
    assert_equal "Tennis is already a sport. Merge Padel into it instead.", flash[:alert]
    patch "/admin/sports/#{paddle.id}", params: { name: "!" }
    assert_equal "Type the sport's name, 2 to 40 letters.", flash[:alert]
  end

  test "merging moves every coach and lesson onto the other sport, and the merged sport goes" do
    paddle = Sport.create!(name: "Paddle")
    padel = Sport.create!(name: "Padel")
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: paddle, hourly_rate_cents: 9000)
    CoachSport.create!(coach_profile: coach_profiles(:mei), sport: padel, hourly_rate_cents: 8000)
    lesson = lessons(:priya_next_sunday)
    lesson.update_columns(sport_id: paddle.id)
    package = Package.create!(coach_profile: coach_profiles(:daniel), sport: paddle, hours: 10, price_cents: 75_000)
    credit = give_credit(users(:priya), 120, sport: paddle)
    purchase = PackagePurchase.create!(package: package, coach_profile: coach_profiles(:daniel), sport: paddle, payer: users(:priya),
                                       hours: 10, price_cents: 75_000, expiry_weeks: 52, payout: "per_lesson")

    code = PromoCode.create!(code: "PADEL20", percent_off: 20, only_sport_ids: [ sports(:tennis).id, paddle.id ])

    post "/admin/sports/#{paddle.id}/merge", params: { into_id: padel.id }
    assert_equal "Paddle is merged into Padel.", flash[:notice]
    assert_nil Sport.find_by(id: paddle.id)
    assert_equal [ sports(:tennis).id, padel.id ], code.reload.only_sport_ids, "a promo code limited to it follows the merge"
    assert_equal [ padel.id ] * 3, [ package, credit, purchase ].map { _1.reload.sport_id }
    assert_equal 9000, coach_profiles(:daniel).coach_sports.find_by!(sport: padel).hourly_rate_cents
    assert_equal padel.id, lesson.reload.sport_id
  end

  test "a merge waits while a coach teaches both sports, and sends staff to compare the two listings" do
    paddle = Sport.create!(name: "Paddle")
    padel = Sport.create!(name: "Padel")
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: paddle, hourly_rate_cents: 9000)
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: padel, hourly_rate_cents: 8000)
    lessons(:priya_next_sunday).update_columns(sport_id: paddle.id)

    post "/admin/sports/#{paddle.id}/merge", params: { into_id: padel.id }
    assert_redirected_to "/admin/sports/#{paddle.id}/compare?with=#{padel.id}"
    assert_match "Daniel Reyes teaches both Paddle and Padel", flash[:alert]
    assert Sport.exists?(paddle.id)

    travel_to(t("2026-12-12 12:00")) { follow_redirect! }
    assert_response :ok
    assert_includes response.body, "Daniel Reyes"
    assert_includes response.body, "S$90"
    assert_includes response.body, "S$80"
    assert_includes response.body, "Keep Paddle"
    assert_includes response.body, "Keep Padel"
    assert_includes response.body, "More lessons"
  end

  test "keeping one listing removes the other and moves its lessons; then the sports merge" do
    paddle = Sport.create!(name: "Paddle")
    padel = Sport.create!(name: "Padel")
    daniel = coach_profiles(:daniel)
    CoachSport.create!(coach_profile: daniel, sport: paddle, hourly_rate_cents: 9000)
    CoachSport.create!(coach_profile: daniel, sport: padel, hourly_rate_cents: 8000)
    lesson = lessons(:priya_next_sunday)
    lesson.update_columns(sport_id: paddle.id)
    rate = lesson.rate_cents

    post "/admin/sports/#{padel.id}/keep", params: { coach_id: daniel.id, drop_id: paddle.id, from_id: paddle.id, into_id: padel.id }
    assert_redirected_to "/admin/sports/#{paddle.id}/compare?with=#{padel.id}"
    assert_match "Daniel Reyes keeps Padel", flash[:notice]
    assert_nil daniel.coach_sports.find_by(sport: paddle)
    assert_equal 8000, daniel.coach_sports.find_by!(sport: padel).hourly_rate_cents
    assert_equal [ padel.id, rate ], [ lesson.reload.sport_id, lesson.rate_cents ]

    follow_redirect!
    assert_includes response.body, "Nobody teaches both Paddle and Padel now."

    post "/admin/sports/#{paddle.id}/merge", params: { into_id: padel.id }
    assert_equal "Paddle is merged into Padel.", flash[:notice]
    assert_nil Sport.find_by(id: paddle.id)
  end

  test "whichever listing a coach keeps, staff come back to the same merge, with the next coach on it" do
    paddle, padel = %w[Paddle Padel].map { Sport.create!(name: _1) }
    %i[daniel mei].each { |coach| [ paddle, padel ].each { |sport| CoachSport.create!(coach_profile: coach_profiles(coach), sport: sport, hourly_rate_cents: 9000) } }
    compare = "/admin/sports/#{paddle.id}/compare?with=#{padel.id}"
    get compare
    keep = css_select("form[action='/admin/sports/#{paddle.id}/keep']").find { _1["data-ask"].start_with?("Keep Paddle for Daniel Reyes and remove their Padel listing?") }
    post keep["action"], params: keep.css("input").to_h { [ _1["name"], _1["value"] ] }
    assert_redirected_to compare
    follow_redirect!
    assert_equal [ "Mei" ], css_select("form[action$='/keep']").map { _1["data-ask"][/Daniel|Mei/] }.uniq
  end

  test "keeping a listing is refused once the coach no longer teaches both" do
    paddle = Sport.create!(name: "Paddle")
    padel = Sport.create!(name: "Padel")
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: padel)

    post "/admin/sports/#{padel.id}/keep", params: { coach_id: coach_profiles(:daniel).id, drop_id: paddle.id }
    assert_equal "Daniel Reyes no longer teaches both Padel and Paddle.", flash[:alert]
    assert coach_profiles(:daniel).coach_sports.exists?(sport: padel)
  end

  test "a sport can't be merged into itself" do
    post "/admin/sports/#{sports(:tennis).id}/merge", params: { into_id: sports(:tennis).id }
    assert_equal "Pick a different sport to merge into.", flash[:alert]
  end
end
