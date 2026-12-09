require "test_helper"

class CoachEarningsTrendApiTest < ActionDispatch::IntegrationTest
  def trend(query = "")
    travel_to(t("2026-12-12 08:45")) { get "/api/v1/coach/earnings_trend#{query}", headers: auth(:daniel) }
    assert_response :ok
    response.parsed_body
  end

  test "GET /api/v1/coach/earnings_trend matches docs/api/examples/coach_earnings_trend.json" do
    body = trend
    assert_matches_example "coach_earnings_trend.json", body
    assert_equal "12m", body["period"]
    assert body["points"].last["so_far"], "the sample coach has earned, and the last point is this month"
  end

  test "the period asked for is answered" do
    body = trend("?period=3m")
    assert_equal [ "3m", "week" ], body.values_at("period", "unit")
  end

  test "the trend is for coaches only" do
    get "/api/v1/coach/earnings_trend"
    assert_response :unauthorized
    get "/api/v1/coach/earnings_trend", headers: auth(:lisa)
    assert_response :forbidden
  end
end
