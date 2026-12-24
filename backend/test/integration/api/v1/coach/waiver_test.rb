require "test_helper"

class CoachWaiverApiTest < ActionDispatch::IntegrationTest
  def error_code = response.parsed_body.dig("error", "code")

  def post_waiver(fixture, params, as: :daniel, at: "2026-12-12 08:45")
    id = fixture.is_a?(Symbol) ? lessons(fixture).id : fixture
    travel_to(t(at)) { post "/api/v1/coach/lessons/#{id}/waiver", params: params, headers: auth(as), as: :json }
  end

  test "the details after a partial waiver can still be changed" do
    post_waiver(:james_wong_cancelled, { minutes: 35 })
    assert_response :ok
    body = response.parsed_body
    assert_equal "Waived Sat 12 Dec: 35 min of credit refunded to James.", body.dig("cancellation", "waived_line")
    assert_equal [ "waive" ], body["actions"]
    options = body.dig("cancellation", "waiver", "options")
    assert_equal [ 35, nil, "Change to 50 min" ], [ body.dig("cancellation", "waiver", "current_minutes"), options[6]["button"], options[9]["button"] ]
  end

  test "weather details carry the waived line too" do
    travel_to(t("2026-12-12 09:25")) do
      post "/api/v1/coach/lessons/#{lessons(:marcus_today).id}/weather_report", params: { stopped_at: "2026-12-12T09:20:00+08:00" }, headers: auth(:daniel), as: :json
    end
    post_waiver(:marcus_today, { minutes: 30 }, at: "2026-12-12 09:30")
    assert_response :ok
    assert_equal "Waived Sat 12 Dec: 0.5 credits refunded to Marcus.", response.parsed_body.dig("weather", "waived_line")
  end

  test "an amount that is not a step is 422 invalid_amount; no minutes is 400" do
    post_waiver(:james_wong_cancelled, { minutes: 6 })
    assert_response :unprocessable_entity
    assert_equal "invalid_amount", error_code
    post_waiver(:james_wong_cancelled, { minutes: "35" })
    assert_response :unprocessable_entity
    post_waiver(:james_wong_cancelled, {})
    assert_response :bad_request
  end

  test "a lesson that cannot be waived is 409 not_waivable" do
    post_waiver(:marcus_today, { minutes: 5 })
    assert_response :conflict
    assert_equal "not_waivable", error_code
  end

  test "another coach's lesson or an unknown id is not found" do
    post_waiver(:mei_nina_confirmed, { minutes: 35 })
    assert_response :not_found
    post_waiver("not-a-uuid", { minutes: 35 })
    assert_response :not_found
  end

  test "test_second_call_changes_nothing" do
    2.times { post_waiver(:james_wong_cancelled, { minutes: 35 }) }
    assert_response :ok
    assert_equal 1, Notification.where(kind: "cancellation_waived").count
  end

  test "credit given back for a lesson that was taught" do
    post_waiver(:alex_sun, { minutes: 30 })
    assert_response :ok
    body = response.parsed_body
    assert_equal "Given back Sat 12 Dec: 0.5 credits refunded to Alex.", body.dig("refund", "waived_line")
    assert_equal [ "waive" ], body["actions"]
    assert_equal 30, body.dig("refund", "waiver", "current_minutes")
    assert_equal 30, CreditBatch.find_by!(lesson: lessons(:alex_sun), source: "refund").minutes
  end
end
