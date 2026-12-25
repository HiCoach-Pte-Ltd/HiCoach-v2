require "test_helper"

# GET /api/v1/coach/briefing (slice 8, piece 7): tomorrow's confirmed lessons and group classes, for the
# screen the 8 pm briefing opens. On Sat 12 Dec at 8:45 am, Daniel has Priya Lim at 8:00 am and Alex Tan at
# 10:00 am on Sunday.
class CoachBriefingApiTest < ActionDispatch::IntegrationTest
  EXAMPLE = Rails.root.join("..", "docs", "api", "examples", "coach_briefing.json")

  def get_briefing(as: :daniel, at: "2026-12-12 08:45", headers: auth(as), **params)
    travel_to(t(at)) { get "/api/v1/coach/briefing", params: params, headers: headers }
  end

  test "the example file is exactly what the endpoint returns for the sample Saturday" do
    get_briefing
    assert_response :ok
    assert_equal JSON.parse(EXAMPLE.read), response.parsed_body
  end

  test "tomorrow's lessons, earliest first, each with its time, student and place" do
    get_briefing
    body = response.parsed_body
    assert_equal [ "2026-12-13", "Tomorrow: 2 lessons, the first at 8:00 am" ], [ body["date"], body["line"] ]
    assert_equal [ [ "lesson", lessons(:priya_next_sunday).id, "8:00 to 9:00 am" ], [ "lesson", lessons(:alex_next_sunday).id, "10:00 to 11:00 am" ] ],
                 body["items"].map { _1.values_at("kind", "id", "time") }
  end

  test "a lesson with no place says that none is agreed yet" do
    lessons(:alex_next_sunday).update_columns(location_name: nil, location_detail: nil)
    get_briefing
    assert_equal [ false, true ], response.parsed_body["items"].map { _1["place"] == "No place agreed yet" }
  end

  test "a group class names its title, and a cancelled lesson isn't listed" do
    group_class = travel_to(t("2026-12-10 10:00")) do
      made = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), starts_at: t("2026-12-13 12:00"),
                                ends_at: t("2026-12-13 13:30"), location_name: "Farrer Park Tennis Centre", capacity: 4, min_students: 1,
                                rates: { "1" => 8000, "2" => 6000, "3" => 5000, "4" => 5500 })
      GroupClassPlace.create!(group_class: made, learner: learners(:marcus), payer: users(:marcus))
      made
    end
    lessons(:alex_next_sunday).update!(status: "cancelled")

    get_briefing
    body = response.parsed_body
    assert_equal "Tomorrow: 1 lesson and 1 group class, the first at 8:00 am", body["line"]
    assert_equal [ "group_class", group_class.id, "Tennis group class", "Farrer Park Tennis Centre", "12:00 to 1:30 pm" ],
                 body["items"].last.values_at("kind", "id", "name", "place", "time")
  end

  test "date picks the day, so a briefing opened after midnight still shows its day" do
    get_briefing(at: "2026-12-13 00:30", date: "2026-12-13")
    assert_equal [ "2026-12-13", "Today: 2 lessons, the first at 8:00 am" ], response.parsed_body.values_at("date", "line")

    get_briefing(date: "2026-12-18")
    assert_equal [ "2026-12-18", "Fri 18 Dec: nothing booked", [] ], response.parsed_body.values_at("date", "line", "items")
  end

  test "a bad date is refused" do
    [ "soon", "2026-13-01", "2026-12-1", "2026-02-30" ].each do |date|
      get_briefing(date: date)
      assert_response :unprocessable_entity, date
      assert_equal "invalid_date", response.parsed_body.dig("error", "code")
    end
  end

  test "only the signed-in coach's own" do
    get_briefing(as: :other_coach, at: "2026-12-13 20:00")
    body = response.parsed_body
    assert_equal "Tomorrow: 1 lesson, at 10:00 am", body["line"]
    assert_equal [ lessons(:mei_nina_confirmed).id ], body["items"].map { _1["id"] }
  end

  test "signed out is 401, and a student is refused" do
    get_briefing(headers: {})
    assert_response :unauthorized

    get_briefing(as: :lisa)
    assert_response :forbidden
  end
end
