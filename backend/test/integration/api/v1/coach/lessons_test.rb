require "test_helper"

class CoachLessonsApiTest < ActionDispatch::IntegrationTest
  EXAMPLE = Rails.root.join("..", "docs", "api", "examples", "coach_lessons.json")

  def get_lessons(as: :daniel, **params)
    travel_to(t("2026-12-12 08:45")) { get "/api/v1/coach/lessons", params: params, headers: auth(as) }
  end

  test "GET /api/v1/coach/lessons matches docs/api/examples/coach_lessons.json" do
    get_lessons(list: "upcoming", page: 1)
    assert_response :ok
    assert_matches_example "coach_lessons.json", response.parsed_body
  end

  test "the example file is exactly what the endpoint returns for the default list, page 1" do
    get_lessons
    assert_equal JSON.parse(EXAMPLE.read), response.parsed_body
    get_lessons(list: "upcoming", page: 1)
    assert_equal JSON.parse(EXAMPLE.read), response.parsed_body
  end

  test "upcoming is the default list" do
    get_lessons
    assert_equal "2026-12-12T09:00:00+08:00", response.parsed_body["lessons"].first["starts_at"]
  end

  test "completed pages by twenty and the last page has no next page" do
    get_lessons(list: "completed")
    assert_equal 20, response.parsed_body["lessons"].size
    assert_equal 2, response.parsed_body["next_page"]
    get_lessons(list: "completed", page: 2)
    assert_response :ok
    assert_equal 3, response.parsed_body["next_page"]
    get_lessons(list: "completed", page: 5)
    assert_nil response.parsed_body["next_page"]
  end

  test "cancelled lists the cancelled lesson with its late-cancellation flag" do
    get_lessons(list: "cancelled")
    assert_equal [ [ "James Wong", true ] ], response.parsed_body["lessons"].map { [ _1["learner_name"], _1["late_cancellation"] ] }
    assert_nil response.parsed_body["next_page"]
  end

  test "an unknown list is refused with invalid_list" do
    get_lessons(list: "everything")
    assert_response :unprocessable_entity
    assert_equal "invalid_list", response.parsed_body.dig("error", "code")
  end

  test "another coach's lessons never appear" do
    get_lessons(list: "upcoming", as: :other_coach)
    assert_equal [ "Nina Park" ], response.parsed_body["lessons"].map { _1["learner_name"] }
    get_lessons(list: "upcoming")
    assert_empty response.parsed_body["lessons"].select { _1["learner_name"] == "Nina Park" }
  end

  test "403 without the coach role, 401 without a token, 404 without a profile" do
    get "/api/v1/coach/lessons", headers: auth(:lisa)
    assert_response :forbidden
    get "/api/v1/coach/lessons"
    assert_response :unauthorized
    get "/api/v1/coach/lessons", headers: auth(:daniel_two)
    assert_response :not_found
  end
end
