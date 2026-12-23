require "test_helper"

class CoachRequestsApiTest < ActionDispatch::IntegrationTest
  EXAMPLE = Rails.root.join("..", "docs", "api", "examples", "coach_requests.json")

  def get_requests(as: :daniel)
    travel_to(t("2026-12-12 08:45")) { get "/api/v1/coach/requests", headers: auth(as) }
  end

  test "GET /api/v1/coach/requests matches docs/api/examples/coach_requests.json" do
    get_requests
    assert_response :ok
    assert_matches_example "coach_requests.json", response.parsed_body
  end

  test "the example file is exactly what the endpoint returns for the sample Saturday" do
    get_requests
    assert_equal JSON.parse(EXAMPLE.read), response.parsed_body
  end

  test "snoozing hides the alarm for 30 minutes, on the coach, and again starts afresh" do
    travel_to(t("2026-12-12 08:45")) { post "/api/v1/coach/requests/snooze", headers: auth(:daniel) }
    assert_response :ok
    assert_equal({ "snoozed_until" => "2026-12-12T09:15:00+08:00" }, response.parsed_body)
    get_requests
    assert_equal "2026-12-12T09:15:00+08:00", response.parsed_body["snoozed_until"]
    assert_equal 4, response.parsed_body["requests"].size, "the requests are still listed"

    travel_to(t("2026-12-12 09:00")) { post "/api/v1/coach/requests/snooze", headers: auth(:daniel) }
    assert_equal "2026-12-12T09:30:00+08:00", response.parsed_body["snoozed_until"]
    travel_to(t("2026-12-12 09:30")) { get "/api/v1/coach/requests", headers: auth(:daniel) }
    assert_nil response.parsed_body["snoozed_until"], "over once the 30 minutes have passed"
  end

  test "one coach's snooze is not another's, and snoozing needs a coach's sign-in" do
    travel_to(t("2026-12-12 08:45")) { post "/api/v1/coach/requests/snooze", headers: auth(:other_coach) }
    assert_response :ok
    get_requests
    assert_nil response.parsed_body["snoozed_until"]
    post "/api/v1/coach/requests/snooze"
    assert_response :unauthorized
  end

  test "the four sample requests, oldest first, with the competing pair named" do
    get_requests
    requests = response.parsed_body["requests"]
    assert_equal [ "James Wu", "Sarah Koh", "Priya Lim", "Alex Tan" ], requests.map { _1.dig("lesson", "learner_name") }
    assert_equal [ [ "Priya Lim" ], [], [ "James Wu" ], [] ], requests.map { _1["also_requested_by"] }
  end

  test "a new coach has no requests" do
    get_requests(as: :new_coach)
    assert_response :ok
    assert_equal({ "requests" => [], "weather_reports" => [], "no_show_reports" => [], "lost_holds" => [],
                   "disagreements" => [], "late_class_cancels" => [], "class_no_show_reports" => [], "rain_notices" => [],
                   "snoozed_until" => nil }, response.parsed_body)
  end

  test "another coach sees only her own request" do
    get_requests(as: :other_coach)
    assert_equal [ "Nina Park" ], response.parsed_body["requests"].map { _1.dig("lesson", "learner_name") }
  end

  test "403 without the coach role, 401 without a token, 404 without a profile" do
    get "/api/v1/coach/requests", headers: auth(:lisa)
    assert_response :forbidden
    get "/api/v1/coach/requests"
    assert_response :unauthorized
    get "/api/v1/coach/requests", headers: auth(:daniel_two)
    assert_response :not_found
  end
end
