require "test_helper"

class CoachTravelApiTest < ActionDispatch::IntegrationTest
  PATH = "/api/v1/coach/travel".freeze

  def coach = coach_profiles(:daniel)
  def ask(verb, **params) = travel_to(t("2026-12-12 08:45")) { public_send(verb, PATH, params: params, headers: auth(:daniel)) }
  def code = response.parsed_body.dig("error", "code")

  def measured_lesson
    home, court = %w[home court].map { Place.create!(google_place_id: "ChIJ#{_1}0000", address: _1) }
    coach.update!(trips_start_place: home)
    create_confirmed(learner: :marcus, starts_at: t("2026-12-08 05:00"), ends_at: t("2026-12-08 06:00"), status: "completed", place: court, location_name: "Court")
  end

  test "GET says whether it can be asked, and POST has the shape of docs/api/examples/coach_travel.json" do
    measured_lesson
    with_trips do |google|
      ask :get
      assert_response :ok
      assert_equal [ true, nil ], response.parsed_body.values_at("ready", "figures")
      assert_empty google.asked

      ask :post, period: "2026-12"
      assert_response :ok
      assert_matches_example "coach_travel.json", response.parsed_body

      ask :post, period: "all"
      assert_response :conflict
      assert_equal "travel_used", code
    end
  end

  test "when Google doesn't answer, or its free requests are gone, the app can say so" do
    measured_lesson
    with_trips do |google|
      google.down = true
      ask :post
      assert_response :service_unavailable
      assert_equal "travel_unavailable", code

      google.down = false
      travel_to(t("2026-12-12 08:45")) { RouteRequestCount.add(Coach::Travel::FREE_REQUESTS) } # counted per month, so in the sample month
      ask :post
      assert_response :conflict
      assert_equal "travel_none_left", code
    end
  end

  test "past the coach's own share of the month it says so" do
    measured_lesson
    with_trips do |google|
      travel_to(t("2026-12-12 08:45")) { RouteRequestCount.add(RouteRequestShare::COACH, by: coach.user) }
      ask :post
      assert_response :conflict
      assert_equal "travel_share_used", code
      assert_equal "You've used your share of HiCoach's look-ups on Google Maps for this month. Try again next month.", response.parsed_body.dig("error", "message")
      assert_empty google.asked
      assert_empty coach.travel_looks
    end
  end

  test "it is for coaches only" do
    get PATH
    assert_response :unauthorized
    get PATH, headers: auth(:lisa)
    assert_response :forbidden
    post PATH, headers: auth(:lisa)
    assert_response :forbidden
  end
end
