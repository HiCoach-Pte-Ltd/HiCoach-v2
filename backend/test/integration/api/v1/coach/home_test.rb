require "test_helper"

class CoachHomeApiTest < ActionDispatch::IntegrationTest
  EXAMPLE = Rails.root.join("..", "docs", "api", "examples", "coach_home.json")

  test "GET /api/v1/coach/home matches docs/api/examples/coach_home.json" do
    travel_to t("2026-12-12 08:45") do
      get "/api/v1/coach/home", headers: auth(:daniel)
    end
    assert_response :ok
    assert_matches_example "coach_home.json", response.parsed_body
  end

  test "the example file is exactly what the endpoint returns for the sample Saturday" do
    travel_to t("2026-12-12 08:45") do
      get "/api/v1/coach/home", headers: auth(:daniel)
    end
    assert_equal JSON.parse(EXAMPLE.read), response.parsed_body
  end

  test "the sample Saturday's figures" do
    travel_to t("2026-12-12 08:45") do
      get "/api/v1/coach/home", headers: auth(:daniel)
    end
    body = response.parsed_body
    assert_not body["money"].key?("this_week_cents")
    assert_equal({ "name" => "December", "earned_cents" => 160_188, "booked_cents" => 76_280, "best_month_cents" => 468_984 }, body["month"])
    assert_equal 148_600, body.dig("money", "wallet_cents")
    assert_equal 4, body["requests_waiting"]
    assert_equal [ "Marcus Tan", "Chloe" ], body.dig("today", "lessons").map { _1["learner_name"] }
    assert_equal "Priya Lim", body.dig("today", "next_lesson", "learner_name")
    assert_equal "2026-12-13T08:00:00+08:00", body.dig("today", "next_lesson", "starts_at")
  end

  test "a login without the coach role gets 403 forbidden" do
    get "/api/v1/coach/home", headers: auth(:lisa)
    assert_response :forbidden
    assert_equal "forbidden", response.parsed_body.dig("error", "code")
  end

  test "no token gets 401" do
    get "/api/v1/coach/home"
    assert_response :unauthorized
  end

  test "a coach login with no coach profile yet gets 404 not_found" do
    get "/api/v1/coach/home", headers: auth(:daniel_two)
    assert_response :not_found
    assert_equal "not_found", response.parsed_body.dig("error", "code")
  end

  test "a new coach gets nulls where there is nothing to show" do
    get "/api/v1/coach/home", headers: auth(:new_coach)
    assert_response :ok
    assert_nil response.parsed_body.dig("month", "earned_cents")
    assert_equal 0, response.parsed_body.dig("month", "booked_cents")
    assert response.parsed_body["today"].key?("next_lesson")
    assert_nil response.parsed_body.dig("today", "next_lesson")
  end
end
