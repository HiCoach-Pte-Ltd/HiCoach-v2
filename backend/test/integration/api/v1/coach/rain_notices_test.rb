require "test_helper"

# The rain notice the coach app shows over any screen (spec, "Rain notice"): it comes with the
# requests, which the app asks for every minute, and is closed on every device at once.
class CoachRainNoticesApiTest < ActionDispatch::IntegrationTest
  EXAMPLE = Rails.root.join("..", "docs", "api", "examples", "rain_notice.json")

  setup do
    place = Place.create!(google_place_id: "ChIJfarrer02", latitude: 1.312901, longitude: 103.850116,
                          position_fetched_at: t("2026-12-10 09:00"))
    lessons(:marcus_today).update_columns(place_id: place.id)
    WeatherFeed.create!(name: "nea_rain", fetched_at: t("2026-12-12 08:45"), payload: {
      "stations" => { "S1" => [ 1.3135, 103.851 ] },
      "readings" => [ { "at" => "2026-12-12T08:40:00+08:00", "mm" => { "S1" => 1.2 } } ]
    })
    travel_to(t("2026-12-12 08:45")) { RefreshRainJob.perform_now }
    @notice = Notification.find_by!(kind: "rain_before_lesson")
  end

  def notices
    travel_to(t("2026-12-12 08:45")) { get "/api/v1/coach/requests", headers: auth(:daniel) }
    response.parsed_body["rain_notices"]
  end

  test "the requests carry the notice, as the example, until it is read" do
    assert_equal [ JSON.parse(EXAMPLE.read).except("id") ], notices.map { _1.except("id") }
    assert_equal [ @notice.id ], notices.pluck("id")

    travel_to(t("2026-12-12 08:45")) { post "/api/v1/coach/rain_notices/#{@notice.id}/read", headers: auth(:daniel) }
    assert_response :no_content
    assert_equal [], notices
  end

  test "another coach can't read it, and it needs a sign-in" do
    post "/api/v1/coach/rain_notices/#{@notice.id}/read", headers: auth(:other_coach)
    assert_response :not_found
    post "/api/v1/coach/rain_notices/#{@notice.id}/read"
    assert_response :unauthorized
    assert_nil @notice.reload.read_at
  end
end
