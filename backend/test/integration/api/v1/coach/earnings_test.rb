require "test_helper"

class CoachEarningsApiTest < ActionDispatch::IntegrationTest
  def earnings(query = "")
    travel_to(t("2026-12-12 08:45")) { get "/api/v1/coach/earnings#{query}", headers: auth(:daniel) }
    assert_response :ok
    response.parsed_body
  end

  test "GET /api/v1/coach/earnings has the shape of docs/api/examples/coach_earnings.json" do
    body = earnings
    assert_matches_example "coach_earnings.json", body
    assert_equal "2026-12", body["period"]
    # The same figures as Home's money card for the sample coach.
    assert_equal({ "label" => "Month to date", "line" => "S$1,601.88", "more_line" => "S$381.40 more expected" }, body["headline"])
  end

  test "the period asked for is answered" do
    body = earnings("?period=2026-11")
    assert_equal [ "2026-11", "S$4,689.84" ], [ body["period"], body["headline"]["line"] ]
    assert_nil body["next_month"]
  end

  test "earnings are for coaches only" do
    get "/api/v1/coach/earnings"
    assert_response :unauthorized
    get "/api/v1/coach/earnings", headers: auth(:lisa)
    assert_response :forbidden
  end
end
