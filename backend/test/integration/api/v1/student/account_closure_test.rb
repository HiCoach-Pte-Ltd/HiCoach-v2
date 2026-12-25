require "test_helper"

# A student or parent closing their own account over the API (Identity::CloseAccount decides it,
# Student::CloseAccount has the student's side and its tests; spec, "A student or parent who
# leaves"). Lisa pays for her daughter Chloe's weekly lessons with Daniel; Sarah Koh has nothing
# booked. It is Sat 12 Dec 2026, 8:45 am.
class StudentAccountClosureApiTest < ActionDispatch::IntegrationTest
  PATH = "/api/v1/student/account_closure".freeze
  CLOSED = "This account has been closed. Write to hello@hicoach.app if you have a question about it.".freeze

  setup do
    travel_to t("2026-12-12 08:45")
    sarah.update!(password: "correct-horse")
  end

  def sarah = users(:sarah_koh)
  def error = response.parsed_body["error"]

  test "GET matches docs/api/examples/student_account_closure.json: a parent with things outstanding reads the list and gets no word to type" do
    give_credit(users(:lisa), 180)
    get PATH, headers: auth(:lisa)
    assert_response :ok
    body = response.parsed_body
    assert_matches_example "student_account_closure.json", body
    assert_nil body["confirm"]
    assert_equal [ "Finish these first", "You can close your account once nothing is outstanding." ], body["outstanding"].values_at("title", "line")
    assert_equal %w[my_credit my_lessons my_weekly], body["outstanding"]["items"].pluck("code").first(3)
    assert(body["outstanding"]["items"].all? { _1.keys == %w[code line where address] && _1.values_at("code", "line", "where").all?(&:present?) })
  end

  test "GET matches docs/api/examples/student_account_closure_ready.json: with nothing outstanding the answer has the word to type" do
    get PATH, headers: auth(:sarah_koh)
    assert_response :ok
    assert_matches_example "student_account_closure_ready.json", response.parsed_body
    assert_nil response.parsed_body["outstanding"]
    assert_equal "CLOSE", response.parsed_body.dig("confirm", "word")
  end

  test "an app that shows what becomes of unused credit closes with it; one from before it is refused, in the words it always had" do
    give_credit(sarah, 180)
    give_credit(sarah, 60, coach_profile: coach_profiles(:mei))
    coach_profiles(:mei).user.update!(switched_off_at: Time.current)
    headers = auth(:sarah_koh)
    get PATH, headers: headers
    assert_equal %w[my_credit], response.parsed_body.dig("outstanding", "items").pluck("code")
    assert_not response.parsed_body.key?("credit")
    post PATH, params: { confirm: "CLOSE" }, headers: headers, as: :json
    assert_equal "close_outstanding", error["code"]

    get PATH, params: { ends_credit: 1 }, headers: headers
    screen = response.parsed_body
    assert_matches_example "student_account_closure_credit.json", screen
    assert_nil screen["outstanding"]
    assert_equal [ "You lose 3 h of tennis credit with Daniel Reyes. Nothing is paid back.",
                   "You lose 1 h of tennis credit with Mei Tan. Nothing is paid back. Mei can't be booked now. To ask about this credit, write to hello@hicoach.app before you close." ],
                 screen.dig("credit", "lines")

    give_credit(sarah, 30, source: "waiver")
    seen = screen.dig("confirm", "credit")
    post PATH, params: { confirm: "CLOSE", credit: seen }, headers: headers, as: :json
    assert_equal [ 409, "close_credit_changed", "Your unused credit has changed. Read what becomes of it, then type CLOSE again." ],
                 [ response.status, *error.values_at("code", "message") ]
    assert_nil sarah.reload.closed_at

    get PATH, params: { ends_credit: 1 }, headers: headers
    post PATH, params: { confirm: "CLOSE", credit: response.parsed_body.dig("confirm", "credit") }, headers: headers, as: :json
    assert_response :ok
    assert sarah.reload.closed_at
  end

  test "POST with something outstanding is refused with 409 and closes nothing" do
    headers = auth(:lisa)
    post PATH, params: { confirm: "CLOSE" }, headers: headers, as: :json
    assert_response :conflict
    assert_equal({ "code" => "close_outstanding", "message" => "Something is still outstanding, so your account can't be closed yet." }, error)
    assert_nil users(:lisa).reload.closed_at
    get "/api/v1/me", headers: headers
    assert_response :ok
  end

  test "POST without the word, or with another, is refused with 422" do
    headers = auth(:sarah_koh)
    [ {}, { confirm: "yes" }, { confirm: [ "CLOSE" ] } ].each do |params|
      post PATH, params: params, headers: headers, as: :json
      assert_response :unprocessable_entity
      assert_equal({ "code" => "close_word", "message" => "Type CLOSE to close your account." }, error)
    end
    assert_nil sarah.reload.closed_at
  end

  test "POST with the word closes the account: every sign-in ends, and each door answers with the closed account's sentence" do
    headers = auth(:sarah_koh)
    other_phone = auth(:sarah_koh)

    post PATH, params: { confirm: "CLOSE" }, headers: headers, as: :json
    assert_response :ok
    assert_matches_example "coach_account_closure_closed.json", response.parsed_body
    assert_equal({ "notice" => "Your HiCoach account is closed." }, response.parsed_body)
    assert_equal t("2026-12-12 08:45"), sarah.reload.closed_at

    [ headers, other_phone ].each do |sent|
      get "/api/v1/student/account", headers: sent
      assert_response :unauthorized
      assert_equal({ "code" => "account_switched_off", "message" => CLOSED }, error)
    end
    post PATH, params: { confirm: "CLOSE" }, headers: headers, as: :json
    assert_response :unauthorized

    # The password went with the account, so it opens nothing and says nothing.
    post "/api/v1/sessions", params: { email: sarah.email, password: "correct-horse" }, as: :json
    assert_equal [ 401, "invalid_login" ], [ response.status, error["code"] ]
    # A sign-in Google or Apple has checked starts a new account with nothing in it.
    sarah.update_columns(google_uid: "g-sarah")
    assert_difference -> { User.count } do
      Identity::GoogleToken.stub(:verify, { uid: "g-sarah", email: sarah.email, name: "Sarah Koh", hd: nil }) do
        post "/api/v1/sessions/google", params: { id_token: "x" }, as: :json
      end
    end
    assert_equal [ 201, [] ], [ response.status, response.parsed_body.dig("user", "roles") ]
    assert_not_equal sarah.id, response.parsed_body.dig("user", "id")
  end

  test "a login that is a coach and a student closes from either side: both doors answer the same screen" do
    ben = users(:new_coach)
    ben.update!(roles: %w[coach student])
    give_credit(ben, 60)
    headers = auth(:new_coach)

    get PATH, headers: headers
    student_door = response.parsed_body
    get "/api/v1/coach/account_closure", headers: headers
    assert_equal student_door, response.parsed_body
    assert_equal [ "Student screens: Use it first, or write to hello@hicoach.app. Closing gives nothing up and pays nothing back." ],
                 student_door["outstanding"]["items"].pluck("where")

    CreditBatch.where(payer: ben).update_all(paid_back_minutes: 60)
    post PATH, params: { confirm: "CLOSE" }, headers: headers, as: :json
    assert_response :ok
    assert ben.reload.closed_at
    get "/api/v1/student/coaches/ben-ong/booking", headers: auth(:lisa)
    assert_response :not_found
  end

  test "the coach of a closed student reads the chat over the API with its line, and can't write in it" do
    chat = Conversation.create!(coach_profile: coach_profiles(:daniel), person: sarah)
    Chat::Post.new(chat, sender: sarah, as: "student", text: "Is Tuesday at 5 free?", now: t("2026-12-11 10:00")).call
    post PATH, params: { confirm: "CLOSE" }, headers: auth(:sarah_koh), as: :json
    daniel = auth(:daniel)

    get "/api/v1/coach/conversations/#{chat.id}", headers: daniel
    assert_response :ok
    assert_equal [ "by_them", "Sarah is no longer on HiCoach. You can still read this chat, but no new messages can be sent.", false ],
                 response.parsed_body["conversation"].values_at("blocked", "blocked_line", "can_block")
    assert_equal [ "Is Tuesday at 5 free?" ], response.parsed_body["messages"].pluck("text")

    post "/api/v1/coach/conversations/#{chat.id}/messages", params: { text: "Hello?" }, headers: daniel, as: :json
    assert_response :conflict
    assert_equal({ "code" => "person_switched_off", "message" => "This person has closed their account." }, error)
    assert_equal 1, chat.messages.count
  end

  test "a signed-out caller can't reach it" do
    get PATH
    assert_response :unauthorized
    post PATH, params: { confirm: "CLOSE" }, as: :json
    assert_response :unauthorized
  end
end
