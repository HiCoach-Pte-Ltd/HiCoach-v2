require "test_helper"

class CoachCancellationApiTest < ActionDispatch::IntegrationTest
  def example(name) = Rails.root.join("..", "docs", "api", "examples", name)
  def error_code = response.parsed_body.dig("error", "code")
  def coach = coach_profiles(:daniel)

  def get_preview(fixture, params, as: :daniel)
    id = fixture.is_a?(Symbol) ? lessons(fixture).id : fixture
    travel_to(t("2026-12-12 08:45")) do
      get "/api/v1/coach/lessons/#{id}/cancellation_preview", params: params, headers: auth(as)
    end
  end

  def post_cancel(fixture, params, as: :daniel)
    id = fixture.is_a?(Symbol) ? lessons(fixture).id : fixture
    travel_to(t("2026-12-12 08:45")) do
      post "/api/v1/coach/lessons/#{id}/cancellation", params: params, headers: auth(as), as: :json
    end
  end

  test "the preview example is exactly what the endpoint returns" do
    get_preview(:priya_next_sunday, { reason: "other", scope: "this_lesson" })
    assert_response :ok
    assert_equal JSON.parse(File.read(example("coach_cancellation_preview.json"))), response.parsed_body
  end

  test "the scope defaults to this lesson" do
    get_preview(:priya_next_sunday, { reason: "student_asked" })
    assert_equal [ "this_lesson", 1 ], response.parsed_body.values_at("scope", "lessons_count")
  end

  test "a note with a NUL character is kept without it, and a note that isn't text is no note" do
    post_cancel(:priya_next_sunday, { reason: "other", scope: "this_lesson", note: "Court\u0000 closed" })
    assert_response :ok
    assert_equal "Court closed", response.parsed_body.dig("cancellation", "note")

    post_cancel(:chloe_today, { reason: "other", scope: "this_lesson", note: [ "a" ] })
    assert_response :ok
    assert_nil response.parsed_body.dig("cancellation", "note")
  end

  test "POST cancels and answers 200 with the lesson details" do
    post_cancel(:priya_next_sunday, { reason: "other", scope: "this_lesson", note: "The court is closed" })
    assert_response :ok
    body = response.parsed_body
    assert_equal [ "cancelled", "coach", "coach" ], [ body.dig("lesson", "status"), body.dig("cancellation", "reason"), body.dig("cancellation", "cancelled_by") ]
    assert_equal "The court is closed", body.dig("cancellation", "note")
    assert_nil body["cancel"]
    assert_equal "Nothing charged to Priya's card", body.dig("payment", "line")
    assert_equal [], body["actions"]
  end

  test "the student asked inside the window: the lesson details offer a waiver" do
    post_cancel(:priya_next_sunday, { reason: "student_asked" })
    assert_response :ok
    assert_equal [ "waive" ], response.parsed_body["actions"]
    assert_equal 60, response.parsed_body.dig("cancellation", "waiver", "max_minutes")
  end

  test "all later on Chloe's series" do
    post_cancel(:chloe_today, { reason: "other", scope: "all_later", note: "Moving overseas" })
    assert_response :ok
    assert_equal "cancelled", recurring_series(:chloe_saturdays).reload.status
    assert_equal 3, Cancellation.where(lesson: recurring_series(:chloe_saturdays).lessons).count
    assert_nil response.parsed_body["series"]
    assert_same_when_sent_again(at: t("2026-12-12 08:46"))
  end

  test "sent again it answers the same, with one penalty point and one notice; another reason is refused" do
    post_cancel(:priya_next_sunday, { reason: "other", scope: "this_lesson", note: "The court is closed" })
    assert_response :ok
    assert_same_when_sent_again(at: t("2026-12-12 08:46"))
    post_cancel(:priya_next_sunday, { reason: "student_asked", scope: "this_lesson", note: "The court is closed" })
    assert_response :conflict
    assert_equal [ "not_cancellable", "This lesson is already cancelled." ], response.parsed_body["error"].values_at("code", "message")
    assert_equal [ 1, 1, 1 ], [ Cancellation.where(lesson: lessons(:priya_next_sunday)).count, coach.penalty_points.count,
                                Notification.where(kind: "lesson_cancelled_by_coach").count ]
  end

  test "cancelled for weather and sent again with its note, which weather doesn't keep: the same answer" do
    travel_to t("2026-12-12 09:30")
    post "/api/v1/coach/lessons/#{lessons(:chloe_today).id}/cancellation", params: { reason: "weather", note: "Heavy rain" }, headers: auth(:daniel), as: :json
    assert_response :ok
    assert_same_when_sent_again
  end

  test "an unknown or missing reason, or an unknown scope, is 422" do
    post_cancel(:priya_next_sunday, { reason: "rain" })
    assert_response :unprocessable_entity
    assert_equal [ "invalid_reason", "That isn't a reason a lesson can be cancelled for." ], response.parsed_body["error"].values_at("code", "message")
    post_cancel(:priya_next_sunday, { reason: "other", scope: "all_later", note: "The court is closed" })
    assert_response :unprocessable_entity
    assert_equal [ "invalid_scope", "That isn't one of the ways to cancel this lesson." ], response.parsed_body["error"].values_at("code", "message")
    get_preview(:priya_next_sunday, { scope: "this_lesson" })
    assert_response :unprocessable_entity
    assert_equal "invalid_reason", error_code
    assert_equal "confirmed", lessons(:priya_next_sunday).reload.status
  end

  test "weather too early is 422 with its own sentence; a detail that isn't one is 422 invalid_reason" do
    post_cancel(:priya_next_sunday, { reason: "other", detail: "bored" })
    assert_response :unprocessable_entity
    assert_equal "invalid_reason", error_code
    post_cancel(:priya_next_sunday, { reason: "weather" })
    assert_response :unprocessable_entity
    assert_equal [ "invalid_reason", "A lesson can be cancelled for weather from 2 hours before it starts." ],
                 response.parsed_body["error"].values_at("code", "message")
    assert_equal "confirmed", lessons(:priya_next_sunday).reload.status
  end

  test "Other with a detail and no typed note cancels, and the lesson says why" do
    post_cancel(:priya_next_sunday, { reason: "other", detail: "unwell" })
    assert_response :ok
    assert_equal [ "coach", nil, "unwell", "Sick" ], response.parsed_body["cancellation"].values_at("reason", "note", "detail", "detail_label")
  end

  test "a lesson link the student hasn't accepted is withdrawn with no reason" do
    lessons(:priya_next_sunday).update!(status: "waiting_for_student")
    get_preview(:priya_next_sunday, {})
    assert_response :ok
    assert_equal [ nil, false ], response.parsed_body.values_at("reason", "note_needed")
    post_cancel(:priya_next_sunday, {})
    assert_response :ok
    assert_equal "cancelled", response.parsed_body.dig("lesson", "status")
    assert_equal 0, coach.penalty_points.count
  end

  test "a lesson that can't be cancelled is 409 not_cancellable, for the preview too" do
    get_preview(:priya_done, { reason: "other" })
    assert_response :conflict
    assert_equal [ "not_cancellable", "That lesson can't be cancelled: it has started, or it isn't booked." ],
                 response.parsed_body["error"].values_at("code", "message")
  end

  test "another coach's lesson, or an id that is no lesson, is not found" do
    post_cancel(:mei_nina_confirmed, { reason: "other", note: "The court is closed" })
    assert_response :not_found
    assert_equal "confirmed", lessons(:mei_nina_confirmed).reload.status
    get_preview(:mei_nina_confirmed, { reason: "other" })
    assert_response :not_found
    post_cancel("not-a-uuid", { reason: "other" })
    assert_response :not_found
  end

  test "403 without the coach role, 401 without a token" do
    post_cancel(:priya_next_sunday, { reason: "other" }, as: :lisa)
    assert_response :forbidden
    post "/api/v1/coach/lessons/#{lessons(:priya_next_sunday).id}/cancellation", params: { reason: "other" }, as: :json
    assert_response :unauthorized
  end
end
