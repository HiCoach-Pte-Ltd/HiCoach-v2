require "test_helper"

class CoachScheduleApiTest < ActionDispatch::IntegrationTest
  EXAMPLE = Rails.root.join("..", "docs", "api", "examples", "coach_schedule.json")

  def get_schedule(as: :daniel, at: "2026-12-12 08:45", **params)
    travel_to(t(at)) { get "/api/v1/coach/schedule", params: params, headers: auth(as) }
  end

  def error_code = response.parsed_body.dig("error", "code")

  test "GET /api/v1/coach/schedule matches docs/api/examples/coach_schedule.json" do
    get_schedule
    assert_response :ok
    assert_matches_example "coach_schedule.json", response.parsed_body
  end

  test "the example file is exactly what the endpoint returns for the sample Saturday" do
    get_schedule
    assert_equal JSON.parse(EXAMPLE.read), response.parsed_body
  end

  test "the sample four weeks" do
    get_schedule
    body = response.parsed_body
    assert_equal [ "2026-12-07", "2027-01-03" ], [ body["from"], body["to"] ]
    assert_equal [ { "id" => coach_holidays(:daniel_christmas).id, "starts_on" => "2026-12-24", "ends_on" => "2026-12-27" } ], body["holidays"]
    assert_equal 4, body["requests_waiting"]
    assert body["calendar_connected"]
    assert_equal 1, body["busy"].size
  end

  test "from and to pick the range, to inclusive" do
    get_schedule(from: "2026-12-07", to: "2026-12-13")
    assert_response :ok
    assert_equal [ "2026-12-07", "2026-12-13" ], [ response.parsed_body["from"], response.parsed_body["to"] ]
    assert_equal "2026-12-13T10:00:00+08:00", response.parsed_body["lessons"].last["starts_at"]
  end

  test "the default range follows the week in Singapore: Sunday night is still the old week" do
    get_schedule(at: "2026-12-13 23:30")
    assert_equal "2026-12-07", response.parsed_body["from"]
    get_schedule(at: "2026-12-14 00:30")
    assert_equal "2026-12-14", response.parsed_body["from"]
  end

  test "a range over 42 days is refused" do
    get_schedule(from: "2026-12-01", to: "2027-02-01")
    assert_response :unprocessable_entity
    assert_equal "range_too_long", error_code
  end

  test "bad dates are refused with invalid_date" do
    [ { from: "soon" }, { from: "2026-13-01" }, { to: "2026-02-30" }, { from: "2026-12-7", to: "2026-12-13" },
      { from: "2026-12-13", to: "2026-12-07" } ].each do |params|
      get_schedule(**params)
      assert_response :unprocessable_entity, params.inspect
      assert_equal "invalid_date", error_code, params.inspect
    end
  end

  test "another coach sees only her own schedule" do
    get_schedule(from: "2026-12-07", to: "2026-12-20", as: :other_coach)
    assert_response :ok
    assert_equal [ "Nina Park" ], response.parsed_body["lessons"].map { _1["learner_name"] }.uniq
    assert_equal [ { "id" => coach_holidays(:mei_week).id, "starts_on" => "2026-12-14", "ends_on" => "2026-12-18" } ], response.parsed_body["holidays"]
  end

  test "a login without the coach role gets 403, no token gets 401, no profile gets 404" do
    get "/api/v1/coach/schedule", headers: auth(:lisa)
    assert_response :forbidden
    get "/api/v1/coach/schedule"
    assert_response :unauthorized
    get "/api/v1/coach/schedule", headers: auth(:daniel_two)
    assert_response :not_found
    assert_equal "not_found", error_code
  end
end
