require "test_helper"

class CoachTravelApiTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def travel(query = "") = travel_to(t("2026-12-12 08:45")) { get "/api/v1/coach/travel#{query}", headers: auth(:daniel) }

  def measured_lesson
    home, court = %w[home court].map { Place.create!(google_place_id: "ChIJ#{_1}0000", address: _1) }
    coach.update!(trips_start_place: home)
    create_confirmed(learner: :marcus, starts_at: t("2026-12-08 05:00"), ends_at: t("2026-12-08 06:00"), status: "completed", place: court, location_name: "Court")
  end

  test "GET /api/v1/coach/travel has the shape of docs/api/examples/coach_travel.json" do
    measured_lesson
    with_trips { travel }
    assert_response :ok
    assert_matches_example "coach_travel.json", response.parsed_body
    assert_equal "Google Maps", response.parsed_body["credit"][/Google Maps/]
  end

  test "when Google doesn't answer the app can ask again" do
    measured_lesson
    with_trips do |google|
      google.down = true
      travel
    end
    assert_response :service_unavailable
    assert_equal "travel_unavailable", response.parsed_body.dig("error", "code")
  end

  test "it is for coaches only" do
    get "/api/v1/coach/travel"
    assert_response :unauthorized
    get "/api/v1/coach/travel", headers: auth(:lisa)
    assert_response :forbidden
  end
end
