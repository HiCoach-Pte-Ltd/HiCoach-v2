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

  # news_mark: the app reads its open screens again when it changes (docs/api/README.md).
  def news_mark(as: :daniel)
    get_requests(as: as)
    assert_response :ok
    response.parsed_body.fetch("news_mark")
  end

  def notice(user, kind: "lesson_cancelled_by_student", at: "2026-12-12 08:40", **more)
    travel_to(t(at)) { Notification.create!(user: users(user), kind: kind, side: "coach", **more) }
  end

  test "the news mark changes with each new notice for the coach, also one saved late, and only then" do
    marks = [ news_mark ]
    assert_equal marks.last, news_mark, "nothing happened"
    notice(:daniel)
    marks << news_mark
    # Recorded a moment before the first, by something that took longer to finish.
    notice(:daniel, at: "2026-12-12 08:39")
    marks << news_mark
    # On the bell too, which counts both sides of a login.
    notice(:daniel, kind: "lesson_cancelled_by_coach", side: "student")
    marks << news_mark
    assert_equal marks.uniq, marks
    assert_equal marks.last, news_mark
  end

  test "a holiday's twenty notices are one change by the time the app asks" do
    before = news_mark
    20.times { notice(:daniel, at: "2026-12-12 08:4#{_1 % 5}") }
    after = news_mark
    assert_not_equal before, after
    assert_equal after, news_mark
  end

  test "reading a notice, keeping its words and chat messages leave the news mark as it is" do
    row = notice(:daniel)
    before = news_mark
    travel_to(t("2026-12-12 08:44")) do
      post "/api/v1/notifications/#{row.id}/read", headers: auth(:daniel)
      assert_response :ok
    end
    row.update_columns(title: "Lesson cancelled", body: "Chloe cancelled.")
    chat = Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa))
    { "student" => :lisa, "coach" => :daniel }.each do |as, sender|
      Chat::Post.new(chat, sender: users(sender), as: as, text: "See you at 11", now: t("2026-12-12 08:44")).call
    end
    assert_equal before, news_mark
  end

  test "someone else's notices don't change the coach's news mark, and the mark says nothing of how many there are" do
    before = news_mark
    notice(:other_coach)
    assert_equal before, news_mark
    assert_not_equal before, news_mark(as: :other_coach)
    assert_not_equal news_mark, news_mark(as: :new_coach), "each login's own, also with no notices"
    assert_match(/\A\h{32}\z/, before)
  end

  test "the Messages number comes along: this coach's unread chat messages" do
    chat = Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa))
    messages = ->(as = :daniel) { get_requests(as: as); response.parsed_body.fetch("unread_messages") }
    before = messages.call
    travel_to(t("2026-12-12 08:44")) { chat.messages.create!(sender: users(:lisa), sent_by: "student", body: "Hi") }
    assert_equal before + 1, messages.call
    assert_equal 0, messages.call(:new_coach)
    chat.update!(coach_read_at: t("2026-12-12 08:45"))
    assert_equal before, messages.call
  end

  test "signed out, a sign-in that was ended and a login that is no coach get no news mark" do
    signed_out = auth(:daniel)
    delete "/api/v1/session", headers: signed_out
    [ {}, signed_out, auth(:lisa) ].each do |headers|
      get "/api/v1/coach/requests", headers: headers
      assert_includes [ 401, 403 ], response.status
      assert_not response.parsed_body.key?("news_mark")
    end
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
                   "disagreements" => [], "late_class_cancels" => [], "class_no_show_reports" => [], "class_weather_reports" => [], "class_disagreements" => [], "rain_notices" => [],
                   "snoozed_until" => nil, "news_mark" => NoticeList.mark(users(:new_coach)), "unread_messages" => 0 }, response.parsed_body)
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
