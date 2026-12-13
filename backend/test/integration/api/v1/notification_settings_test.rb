require "test_helper"

# GET and PATCH /api/v1/me/notifications (slice 8, piece 10): the coach's daily briefing switch, the only
# notice anyone can turn off. That a coach with it off gets no briefing is in
# test/services/reminders/briefing_test.rb ("a coach who turned the briefing off gets none").
class NotificationSettingsApiTest < ActionDispatch::IntegrationTest
  test "signed out is 401" do
    get "/api/v1/me/notifications"
    assert_response :unauthorized
    patch "/api/v1/me/notifications", params: { daily_briefing: false }, as: :json
    assert_response :unauthorized
  end

  test "a coach reads the briefing switch, on until turned off" do
    get "/api/v1/me/notifications", headers: auth(:daniel)
    assert_response :ok
    assert_equal({ "coach" => true, "daily_briefing" => true }, response.parsed_body)
  end

  test "a coach turns it off, then on, each twice, with the same answer each time" do
    headers = auth(:daniel)
    [ false, false, true, true ].each do |on|
      patch "/api/v1/me/notifications", params: { daily_briefing: on }, headers: headers, as: :json
      assert_response :ok
      assert_equal({ "coach" => true, "daily_briefing" => on }, response.parsed_body)
      assert_equal on, coach_profiles(:daniel).reload.daily_briefing
    end
  end

  test "a student has no switch and can't set one" do
    headers = auth(:lisa)
    get "/api/v1/me/notifications", headers: headers
    assert_response :ok
    assert_equal({ "coach" => false, "daily_briefing" => nil }, response.parsed_body)

    patch "/api/v1/me/notifications", params: { daily_briefing: false }, headers: headers, as: :json
    assert_response :forbidden
    assert_equal "forbidden", response.parsed_body.dig("error", "code")
  end

  test "a switched-off account is told why, on both" do
    headers = auth(:daniel)
    users(:daniel).update_columns(switched_off_at: Time.current)

    get "/api/v1/me/notifications", headers: headers
    assert_response :unauthorized
    assert_equal Identity::Access::CODE, response.parsed_body.dig("error", "code")

    patch "/api/v1/me/notifications", params: { daily_briefing: false }, headers: headers, as: :json
    assert_response :unauthorized
    assert_equal Identity::Access::CODE, response.parsed_body.dig("error", "code")
    assert coach_profiles(:daniel).reload.daily_briefing
  end

  test "a coach login with no coach profile yet has no switch and can't set one" do
    users(:lisa).update_columns(roles: [ "student", "parent", "coach" ])
    assert_nil users(:lisa).coach_profile
    headers = auth(:lisa)

    get "/api/v1/me/notifications", headers: headers
    assert_equal({ "coach" => false, "daily_briefing" => nil }, response.parsed_body)

    patch "/api/v1/me/notifications", params: { daily_briefing: false }, headers: headers, as: :json
    assert_response :forbidden
  end

  test "a form-encoded true is text, not a boolean, so it is refused" do
    patch "/api/v1/me/notifications", params: { daily_briefing: "true" }, headers: auth(:daniel)
    assert_response :unprocessable_entity
    assert_equal "invalid_daily_briefing", response.parsed_body.dig("error", "code")
  end

  test "anything but true or false is refused, and the switch stays" do
    headers = auth(:daniel)
    [ { daily_briefing: "false" }, { daily_briefing: nil }, { daily_briefing: 0 }, {} ].each do |body|
      patch "/api/v1/me/notifications", params: body, headers: headers, as: :json
      assert_response :unprocessable_entity, body.inspect
      assert_equal "invalid_daily_briefing", response.parsed_body.dig("error", "code")
    end
    assert coach_profiles(:daniel).reload.daily_briefing
  end
end
