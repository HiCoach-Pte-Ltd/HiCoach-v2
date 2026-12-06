require "test_helper"

class CoachLessonApiTest < ActionDispatch::IntegrationTest
  def example(name) = Rails.root.join("..", "docs", "api", "examples", name)

  def get_lesson(fixture, as: :daniel)
    id = fixture.is_a?(Symbol) ? lessons(fixture).id : fixture
    travel_to(t("2026-12-12 08:45")) { get "/api/v1/coach/lessons/#{id}", headers: auth(as) }
  end

  def error_code = response.parsed_body.dig("error", "code")

  test "GET /api/v1/coach/lessons/:id matches both example files' shape" do
    get_lesson(:chloe_today)
    assert_response :ok
    assert_matches_example "coach_lesson.json", response.parsed_body
    get_lesson(:james_wong_cancelled)
    assert_response :ok
    assert_matches_example "coach_lesson_cancelled_late.json", response.parsed_body
  end

  test "both example files are exactly what the endpoint returns" do
    get_lesson(:chloe_today)
    assert_equal JSON.parse(example("coach_lesson.json").read), response.parsed_body
    get_lesson(:james_wong_cancelled)
    assert_equal JSON.parse(example("coach_lesson_cancelled_late.json").read), response.parsed_body
  end

  test "another coach's lesson is not found" do
    get_lesson(:mei_nina_confirmed)
    assert_response :not_found
    assert_equal "not_found", error_code
  end

  test "an id that is no lesson is not found" do
    [ "6f1c2b9e-0000-4000-8000-000000000000", "not-a-uuid" ].each do |id|
      get_lesson(id)
      assert_response :not_found, id
      assert_equal "not_found", error_code
    end
  end

  test "403 without the coach role, 401 without a token, 404 without a profile" do
    get_lesson(:chloe_today, as: :lisa)
    assert_response :forbidden
    get "/api/v1/coach/lessons/#{lessons(:chloe_today).id}"
    assert_response :unauthorized
    get_lesson(:chloe_today, as: :daniel_two)
    assert_response :not_found
  end
end
