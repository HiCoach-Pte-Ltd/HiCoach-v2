require "test_helper"

class CoachStatsApiTest < ActionDispatch::IntegrationTest
  def stats(query = "")
    travel_to(t("2026-12-12 08:45")) { get "/api/v1/coach/stats#{query}", headers: auth(:daniel) }
    assert_response :ok
    response.parsed_body
  end

  test "GET /api/v1/coach/stats has the shape of docs/api/examples/coach_stats.json" do
    asked = create_request(learner: :marcus, starts_at: t("2027-01-05 07:00"), ends_at: t("2027-01-05 08:00"), created_at: t("2026-12-11 11:00"))
    LessonEvent.record!(asked, "declined", at: t("2026-12-11 11:42"), user: users(:daniel))
    body = stats
    assert_matches_example "coach_stats.json", body
    assert_equal [ "2026-12", "Your open hours, December so far", "Rest of December" ],
                 [ body["period"], body["hours"]["title"], body["rest"]["title"] ]
    assert_equal [ 100, 100 ], [ body["hours"], body["rest"] ].map { |hours| hours["parts"].sum { _1["percent"] } }
  end

  test "the period asked for is answered" do
    body = stats("?period=2026-11")
    assert_equal [ "2026-11", nil ], [ body["period"], body["rest"] ]
  end

  test "stats are for coaches only" do
    get "/api/v1/coach/stats"
    assert_response :unauthorized
    get "/api/v1/coach/stats", headers: auth(:lisa)
    assert_response :forbidden
  end
end
