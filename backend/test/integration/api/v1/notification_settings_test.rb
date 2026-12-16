require "test_helper"

# GET and PATCH /api/v1/me/notifications (slice 8, piece 10; slice 11, piece 4): the coach's daily briefing
# switch and the switch for the notice of a new review, the only notices anyone can turn off. That a coach
# with the briefing off gets none is in test/services/reminders/briefing_test.rb ("a coach who turned the
# briefing off gets none"); that a coach with the review notice off isn't told is below and in
# test/services/reviews/write_test.rb.
class NotificationSettingsApiTest < ActionDispatch::IntegrationTest
  ON = { "coach" => true, "daily_briefing" => true, "review_notices" => true }.freeze
  NONE = { "coach" => false, "daily_briefing" => nil, "review_notices" => nil }.freeze

  test "signed out is 401" do
    get "/api/v1/me/notifications"
    assert_response :unauthorized
    patch "/api/v1/me/notifications", params: { daily_briefing: false }, as: :json
    assert_response :unauthorized
  end

  test "a coach reads both switches, on until turned off" do
    get "/api/v1/me/notifications", headers: auth(:daniel)
    assert_response :ok
    assert_equal ON, response.parsed_body
  end

  test "a coach turns the briefing off, then on, each twice, with the same answer each time" do
    headers = auth(:daniel)
    [ false, false, true, true ].each do |on|
      patch "/api/v1/me/notifications", params: { daily_briefing: on }, headers: headers, as: :json
      assert_response :ok
      assert_equal ON.merge("daily_briefing" => on), response.parsed_body
      assert_equal on, coach_profiles(:daniel).reload.daily_briefing
    end
  end

  test "a coach turns the review notice off, then on, each twice, and the briefing stays as it is" do
    headers = auth(:daniel)
    [ false, false, true, true ].each do |on|
      patch "/api/v1/me/notifications", params: { review_notices: on }, headers: headers, as: :json
      assert_response :ok
      assert_equal ON.merge("review_notices" => on), response.parsed_body
      assert_equal [ true, on ], coach_profiles(:daniel).reload.values_at(:daily_briefing, :review_notices)
    end

    patch "/api/v1/me/notifications", params: { daily_briefing: false, review_notices: false }, headers: headers, as: :json
    assert_equal ON.merge("daily_briefing" => false, "review_notices" => false), response.parsed_body
  end

  test "with the review notice off, Lisa's review tells Daniel nothing; turned on again, the next new one does" do
    lisa_rates = -> { Reviews::Write.call(author: users(:lisa), coach: CoachProfile.find(coach_profiles(:daniel).id), stars: 5, words: nil, now: t("2026-12-12 12:30")) }
    patch "/api/v1/me/notifications", params: { review_notices: false }, headers: auth(:daniel), as: :json
    lisa_rates.()
    assert_empty Notification.where(kind: "review_left")

    patch "/api/v1/me/notifications", params: { review_notices: true }, headers: auth(:daniel), as: :json
    Reviews::Delete.call(author: users(:lisa), coach: coach_profiles(:daniel))
    lisa_rates.()
    assert_equal [ users(:daniel).id ], Notification.where(kind: "review_left").pluck(:user_id)
  end

  test "a student has no switch and can't set one" do
    headers = auth(:lisa)
    get "/api/v1/me/notifications", headers: headers
    assert_response :ok
    assert_equal NONE, response.parsed_body

    [ { daily_briefing: false }, { review_notices: false } ].each do |body|
      patch "/api/v1/me/notifications", params: body, headers: headers, as: :json
      assert_response :forbidden
      assert_equal "forbidden", response.parsed_body.dig("error", "code")
    end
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
    assert_equal NONE, response.parsed_body

    patch "/api/v1/me/notifications", params: { daily_briefing: false }, headers: headers, as: :json
    assert_response :forbidden
  end

  test "a form-encoded true is text, not a boolean, so it is refused" do
    patch "/api/v1/me/notifications", params: { daily_briefing: "true" }, headers: auth(:daniel)
    assert_response :unprocessable_entity
    assert_equal "invalid_daily_briefing", response.parsed_body.dig("error", "code")
  end

  test "anything but true or false is refused, and both switches stay" do
    headers = auth(:daniel)
    [ { daily_briefing: "false" }, { daily_briefing: nil }, { daily_briefing: 0 }, {} ].each do |body|
      patch "/api/v1/me/notifications", params: body, headers: headers, as: :json
      assert_response :unprocessable_entity, body.inspect
      assert_equal "invalid_daily_briefing", response.parsed_body.dig("error", "code")
    end
    [ { review_notices: "false" }, { review_notices: nil }, { daily_briefing: false, review_notices: 1 } ].each do |body|
      patch "/api/v1/me/notifications", params: body, headers: headers, as: :json
      assert_response :unprocessable_entity, body.inspect
      assert_equal "invalid_review_notices", response.parsed_body.dig("error", "code")
    end
    assert_equal [ true, true ], coach_profiles(:daniel).reload.values_at(:daily_briefing, :review_notices)
  end
end
