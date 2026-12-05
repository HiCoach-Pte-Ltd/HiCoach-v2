require "test_helper"

class CoachHomeApiTest < ActionDispatch::IntegrationTest
  test "GET /api/v1/coach/home matches docs/api/examples/coach_home.json" do
    travel_to t("2026-12-12 08:45") do
      get "/api/v1/coach/home", headers: auth(:daniel)
    end
    assert_response :ok
    assert_matches_example "coach_home.json", response.parsed_body
  end

  test "the sample Saturday's figures" do
    travel_to t("2026-12-12 08:45") do
      get "/api/v1/coach/home", headers: auth(:daniel)
    end
    body = response.parsed_body
    assert_equal 40_000, body.dig("money", "this_week_cents")
    assert_equal 148_600, body.dig("money", "wallet_cents")
    assert_equal 3, body["requests_waiting"]
    assert_equal [ "Marcus Tan", "Chloe" ], body.dig("today", "lessons").map { _1["learner_name"] }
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
    assert_nil response.parsed_body.dig("money", "this_week_cents")
  end
end
