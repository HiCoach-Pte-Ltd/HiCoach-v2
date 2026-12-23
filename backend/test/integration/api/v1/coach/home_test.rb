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
    # `setup` is left out: the example shows a coach who is set up (so the app's Home tests draw no
    # "Get set up" card), and the fixtures aren't. Its shape is checked above, its values below.
    assert_equal JSON.parse(EXAMPLE.read).except("setup"), response.parsed_body.except("setup")
  end

  test "Home carries the set-up progress" do
    travel_to t("2026-12-12 08:45") do
      get "/api/v1/coach/home", headers: auth(:daniel)
    end
    assert_equal Coach::SetupProgress.new(coach_profiles(:daniel)).call.as_json, response.parsed_body["setup"]
  end

  test "Home carries the number of chat messages the coach hasn't read" do
    chat = Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa))
    Chat::Post.new(chat, sender: users(:lisa), as: "student", text: "See you at 11.", now: t("2026-12-12 08:30")).call
    Chat::Post.new(chat, sender: users(:lisa), as: "student", text: "Court 3?", now: t("2026-12-12 08:31")).call
    travel_to t("2026-12-12 08:45") do
      get "/api/v1/coach/home", headers: auth(:daniel)
    end
    assert_equal 2, response.parsed_body["unread_messages"]
  end

  test "the sample Saturday's figures" do
    travel_to t("2026-12-12 08:45") do
      get "/api/v1/coach/home", headers: auth(:daniel)
    end
    body = response.parsed_body
    assert_not body["money"].key?("this_week_cents")
    assert_equal({ "name" => "December", "earned_cents" => 159_852, "booked_cents" => 38_060, "best_month_cents" => 468_336, "best_since_moving" => false, "old_app_line" => nil }, body["month"])
    assert_equal [ 139_956, 7_612, true ], body["money"].values_at("wallet_cents", "pending_cents", "can_withdraw")
    assert_equal 4, body["requests_waiting"]
    assert_equal [ [ "Alex Tan", 30_448 ], [ "Priya Lim", 30_448 ], [ "Chloe", 22_836 ], [ "James Wong", 22_836 ], [ "Marcus Tan", 22_836 ] ],
                 body.dig("students", "top").map(&:values)
    assert_equal [], body.dig("students", "lines")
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
    assert response.parsed_body.key?("students")
    assert_nil response.parsed_body["students"]
  end
end
