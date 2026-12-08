require "test_helper"

# Rain on the coach's lesson cards (spec, "Weather on the lesson card", 8 Dec 2026), as Home, the
# schedule and a lesson's own screen carry it. On the sample Saturday at 8:45 am, Marcus's 9:00 am
# lesson at Farrer Park Tennis Centre is 15 minutes away.
class CoachLessonRainApiTest < ActionDispatch::IntegrationTest
  EXAMPLE = Rails.root.join("..", "docs", "api", "examples", "lesson_rain.json")

  setup do
    place = Place.create!(google_place_id: "ChIJfarrer02", latitude: 1.312901, longitude: 103.850116,
                          position_fetched_at: t("2026-12-10 09:00"))
    lessons(:marcus_today).update_columns(place_id: place.id)
    RainForecast.create!(place: place, fetched_at: t("2026-12-12 08:00"),
                         blocks: [ { "at" => "2026-12-12T08:00:00+08:00", "chance" => 60 }, { "at" => "2026-12-12T11:00:00+08:00", "chance" => 35 } ])
    WeatherFeed.create!(name: "nea_two_hour", fetched_at: t("2026-12-12 08:40"), payload: {
      "from" => "2026-12-12T08:30:00+08:00", "to" => "2026-12-12T10:30:00+08:00",
      "areas" => [ { "name" => "Kallang", "latitude" => 1.312, "longitude" => 103.862, "words" => "Thundery Showers" } ]
    })
    WeatherFeed.create!(name: "nea_rain", fetched_at: t("2026-12-12 08:45"), payload: {
      "stations" => { "S1" => [ 1.3135, 103.851 ] },
      "readings" => [ { "at" => "2026-12-12T08:20:00+08:00", "wet" => { "S1" => 1.2 } }, { "at" => "2026-12-12T08:45:00+08:00", "wet" => {} } ]
    })
  end

  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)

  test "Home's card for a lesson an hour away carries the rain example, and the others carry none" do
    at_sample_time { get "/api/v1/coach/home", headers: auth(:daniel) }
    assert_response :ok
    marcus, chloe = response.parsed_body.dig("today", "lessons")
    assert_equal JSON.parse(EXAMPLE.read), marcus["rain"]
    assert_nil chloe["rain"], "Chloe's place was only typed"
  end

  test "the schedule and the lesson's own screen carry the same" do
    at_sample_time { get "/api/v1/coach/schedule", headers: auth(:daniel) }
    assert_response :ok
    card = response.parsed_body["lessons"].find { _1["id"] == lessons(:marcus_today).id }
    assert_equal JSON.parse(EXAMPLE.read), card["rain"]

    at_sample_time { get "/api/v1/coach/lessons/#{lessons(:marcus_today).id}", headers: auth(:daniel) }
    assert_response :ok
    assert_equal JSON.parse(EXAMPLE.read), response.parsed_body.dig("lesson", "rain")
  end
end
