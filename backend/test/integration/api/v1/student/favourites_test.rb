require "test_helper"
require Rails.root.join("test/support/explore_world")

# The heart in the app (slice 11, piece 7): PUT and DELETE /api/v1/student/coaches/:slug/favourite for the
# signed-in login, and favourite in the booking screen's coach.
class StudentFavouritesApiTest < ActionDispatch::IntegrationTest
  include ExploreWorld

  setup { travel_to(t("2026-12-14 10:00")) }

  def path(slug = "ada-low") = "/api/v1/student/coaches/#{slug}/favourite"
  def lisa = users(:lisa)

  def assert_not_found
    assert_response :not_found
    assert_equal [ "not_found", "That coach's page isn't open." ], response.parsed_body["error"].values_at("code", "message")
  end

  test "signed out, both answer 401 and nothing is saved" do
    make_coach("Ada Low")
    put path
    assert_response :unauthorized
    delete path
    assert_response :unauthorized
    assert_empty Favourite.all
  end

  test "PUT keeps the coach and DELETE takes them out, each answering the state, the same twice" do
    ada = make_coach("Ada Low")
    headers = auth(:lisa)

    2.times do
      put path, headers: headers
      assert_response :ok
      assert_equal({ "favourite" => true, "heart_label" => "Remove Ada Low from your favourites" }, response.parsed_body)
    end
    assert_equal 1, Favourite.where(user: lisa, coach_profile: ada).count
    assert_equal [ "Ada Low" ], Favourites::For.coaches(lisa).map { _1.user.name }

    2.times do
      delete path, headers: headers
      assert_response :ok
      assert_equal({ "favourite" => false, "heart_label" => "Add Ada Low to your favourites" }, response.parsed_body)
    end
    assert_empty Favourite.all
  end

  test "another login's favourite is its own" do
    ada = make_coach("Ada Low")
    Favourites::Add.call(user: users(:marcus), coach: ada)
    delete path, headers: auth(:lisa)
    assert_response :ok
    assert Favourite.exists?(user: users(:marcus), coach_profile: ada), "Lisa's DELETE leaves Marcus's"
  end

  test "404 for a coach who isn't there, can't be booked, is switched off or is the login's own" do
    make_coach("No Hours", hours: false)
    off = make_coach("Ada Low")
    off.user.update_columns(switched_off_at: Time.current)
    headers = auth(:lisa)

    [ "nobody-here", "no-hours", "ada-low" ].each do |slug|
      put path(slug), headers: headers
      assert_not_found
    end
    own = make_coach("Cara Lim")
    own.user.update!(password: "correct-horse")
    post "/api/v1/sessions", params: { email: own.user.email, password: "correct-horse" }, as: :json
    put path("cara-lim"), headers: bearer(response.parsed_body.fetch("token"))
    assert_not_found
    delete path("nobody-here"), headers: headers
    assert_not_found
    assert_empty Favourite.all
  end

  test "removing one already a favourite always works: a switched-off coach, one hidden for points" do
    ada = make_coach("Ada Low")
    cara = make_coach("Cara Lim")
    [ ada, cara ].each { Favourites::Add.call(user: lisa, coach: _1) }
    ada.user.update_columns(switched_off_at: Time.current)
    give_points(cara, 5)
    headers = auth(:lisa)

    put path("cara-lim"), headers: headers
    assert_equal true, response.parsed_body["favourite"], "hidden for points, still kept"
    [ "ada-low", "cara-lim" ].each do |slug|
      delete path(slug), headers: headers
      assert_response :ok
      assert_equal false, response.parsed_body["favourite"]
    end
    assert_empty Favourite.all
  end

  test "favourite in the booking screen's coach" do
    ada = make_coach("Ada Low")
    headers = auth(:lisa)
    get "/api/v1/student/coaches/ada-low/booking", headers: headers
    assert_response :ok
    assert_equal [ false, "Add Ada Low to your favourites", true ], response.parsed_body["coach"].values_at("favourite", "heart_label", "heart")

    Favourites::Add.call(user: lisa, coach: ada)
    get "/api/v1/student/coaches/ada-low/booking", headers: headers
    assert_equal [ true, "Remove Ada Low from your favourites" ], response.parsed_body["coach"].values_at("favourite", "heart_label")
    get "/api/v1/student/coaches/ada-low/booking", headers: auth(:daniel)
    assert_equal false, response.parsed_body.dig("coach", "favourite"), "Lisa's, not Daniel's"

    # A coach who stops taking bookings (no weekly hours) shows no heart, unless already a favourite.
    ada.weekly_availabilities.delete_all
    get "/api/v1/student/coaches/ada-low/booking", headers: headers
    assert_equal true, response.parsed_body.dig("coach", "heart"), "Lisa can still take hers away"
    get "/api/v1/student/coaches/ada-low/booking", headers: auth(:daniel)
    assert_equal false, response.parsed_body.dig("coach", "heart")
  end
end
