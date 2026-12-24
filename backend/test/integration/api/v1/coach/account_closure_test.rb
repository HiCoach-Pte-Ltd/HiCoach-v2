require "test_helper"

# A coach closing their own account over the API (Coach::CloseAccount has the rules and their tests;
# spec, "A coach who leaves"). Daniel has lessons, students with credit and requests waiting; Ben Ong
# has just signed up and has nothing outstanding. It is Sat 12 Dec 2026, 8:45 am.
class CoachAccountClosureApiTest < ActionDispatch::IntegrationTest
  PATH = "/api/v1/coach/account_closure".freeze
  CLOSED = "This account has been closed. Write to hello@hicoach.app if you have a question about it.".freeze

  setup { travel_to t("2026-12-12 08:45") }

  def ben = users(:new_coach)
  def error = response.parsed_body["error"]

  test "GET matches docs/api/examples/coach_account_closure.json: a coach with things outstanding reads the list and gets no word to type" do
    get PATH, headers: auth(:daniel)
    assert_response :ok
    body = response.parsed_body
    assert_matches_example "coach_account_closure.json", body
    assert_nil body["confirm"]
    assert_equal [ "Finish these first", "You can close your account once nothing is outstanding." ], body["outstanding"].values_at("title", "line")
    assert_includes body["outstanding"]["items"].pluck("code"), "lessons"
    assert(body["outstanding"]["items"].all? { _1.keys == %w[code line where address] && _1.values_at("code", "line", "where").all?(&:present?) })
  end

  test "GET matches docs/api/examples/coach_account_closure_ready.json: with nothing outstanding the answer has the word to type" do
    get PATH, headers: auth(:new_coach)
    assert_response :ok
    assert_matches_example "coach_account_closure_ready.json", response.parsed_body
    assert_nil response.parsed_body["outstanding"]
    assert_equal "CLOSE", response.parsed_body.dig("confirm", "word")
  end

  test "POST with something outstanding is refused with 409 and closes nothing" do
    headers = auth(:daniel)
    post PATH, params: { confirm: "CLOSE" }, headers: headers, as: :json
    assert_response :conflict
    assert_equal({ "code" => "close_outstanding", "message" => "Something is still outstanding, so your account can't be closed yet." }, error)
    assert_nil users(:daniel).reload.closed_at
    get "/api/v1/me", headers: headers
    assert_response :ok
  end

  test "POST without the word, or with another, is refused with 422" do
    headers = auth(:new_coach)
    [ {}, { confirm: "yes" }, { confirm: [ "CLOSE" ] } ].each do |params|
      post PATH, params: params, headers: headers, as: :json
      assert_response :unprocessable_entity
      assert_equal({ "code" => "close_word", "message" => "Type CLOSE to close your account." }, error)
    end
    assert_nil ben.reload.closed_at
  end

  test "POST with the word closes the account: every sign-in ends, and each door answers with the closed account's sentence" do
    headers = auth(:new_coach)
    other_phone = auth(:new_coach)

    post PATH, params: { confirm: "CLOSE" }, headers: headers, as: :json
    assert_response :ok
    assert_matches_example "coach_account_closure_closed.json", response.parsed_body
    assert_equal({ "notice" => "Your HiCoach account is closed." }, response.parsed_body)
    assert_equal t("2026-12-12 08:45"), ben.reload.closed_at

    # The token that closed it, and the one on another phone: 401 with the code the app signs out on.
    [ headers, other_phone ].each do |sent|
      get "/api/v1/me", headers: sent
      assert_response :unauthorized
      assert_equal({ "code" => "account_switched_off", "message" => CLOSED }, error)
    end
    # A second close is no different.
    post PATH, params: { confirm: "CLOSE" }, headers: headers, as: :json
    assert_response :unauthorized
    assert_equal CLOSED, error["message"]

    # The password went with the account, so it opens nothing and says nothing.
    post "/api/v1/sessions", params: { email: ben.email, password: "correct-horse" }, as: :json
    assert_equal [ 401, "invalid_login" ], [ response.status, error["code"] ]
    # A sign-in Google has checked starts a new account with nothing in it.
    ben.update_columns(google_uid: "g-ben")
    Identity::GoogleToken.stub(:verify, { uid: "g-ben", email: ben.email, name: "Ben Ong", hd: nil }) do
      post "/api/v1/sessions/google", params: { id_token: "x", adult: true }, as: :json
    end
    assert_equal [ 201, [] ], [ response.status, response.parsed_body.dig("user", "roles") ]
    assert_not_equal ben.id, response.parsed_body.dig("user", "id")
  end

  test "the booking screens of a closed coach answer not found, as for a coach who doesn't exist" do
    get "/api/v1/student/coaches/ben-ong/booking", headers: auth(:lisa)
    found = response.status
    post PATH, params: { confirm: "CLOSE" }, headers: auth(:new_coach), as: :json
    assert_response :ok

    get "/api/v1/student/coaches/ben-ong/booking", headers: auth(:lisa)
    assert_response :not_found
    assert_not_equal 404, found, "the booking screen was there before closing"
  end

  test "a student who has a chat with a closed coach still reads it over the API, and can't write in it" do
    chat = Conversation.create!(coach_profile: coach_profiles(:new_coach), person: users(:lisa))
    Chat::Post.new(chat, sender: users(:lisa), as: "student", text: "Is Tuesday at 5 free?", now: t("2026-12-11 10:00")).call
    post PATH, params: { confirm: "CLOSE" }, headers: auth(:new_coach), as: :json
    lisa = auth(:lisa)

    get "/api/v1/student/chats", headers: lisa
    assert_equal [ chat.id ], response.parsed_body["chats"].pluck("id")
    get "/api/v1/student/chats/ben-ong", headers: lisa
    assert_response :ok
    assert_equal [ [ "Is Tuesday at 5 free?" ], false, "Ben is no longer on HiCoach. You can still read this chat, but no new messages can be sent." ],
                 [ response.parsed_body["messages"].pluck("text"), response.parsed_body["can_write"], response.parsed_body["blocked_line"] ]

    post "/api/v1/student/chats/ben-ong/messages", params: { text: "Hello?" }, headers: lisa, as: :json
    assert_response :conflict
    assert_equal 1, chat.messages.count

    # Someone with no chat with Ben doesn't find him at all.
    users(:marcus).update!(password: "correct-horse")
    get "/api/v1/student/chats/ben-ong", headers: auth(:marcus)
    assert_response :not_found
  end

  test "a student and a signed-out caller can't reach it" do
    get PATH
    assert_response :unauthorized
    get PATH, headers: auth(:lisa)
    assert_response :forbidden
    post PATH, params: { confirm: "CLOSE" }, headers: auth(:lisa), as: :json
    assert_response :forbidden
    assert_nil users(:lisa).reload.closed_at
  end
end
