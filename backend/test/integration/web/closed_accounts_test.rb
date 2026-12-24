require "test_helper"
require "minitest/mock"

# A coach who closed their own account (Coach::CloseAccount), on hicoach.app. Joshua, 21 Dec 2026:
# "the profile and booking page are hidden at once, the chats stay to read only". Ben Ong closes on
# Sat 12 Dec 2026 at 8:45 am; Lisa had a chat with him.
class WebClosedAccountsTest < ActionDispatch::IntegrationTest
  CLOSED = "This account has been closed. Write to hello@hicoach.app if you have a question about it.".freeze
  READ_ONLY = "Ben is no longer on HiCoach. You can still read this chat, but no new messages can be sent.".freeze

  def ben = coach_profiles(:new_coach)
  def now = t("2026-12-12 08:45")
  def close = travel_to(now) { Identity::CloseAccount.new(ben.user).close!("CLOSE") }

  def sign_in_on_web(user, return_to: "/home")
    post "/auth/password", params: { email: user.email, password: "correct-horse", return_to: return_to }
  end

  test "a closed coach's booking page is not found, by its address and by an older one, and nothing can be booked" do
    CoachSport.create!(coach_profile: ben, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachProfileOldSlug.create!(coach_profile: ben, slug: "coach-ben")
    travel_to(now) { get "/ben-ong" }
    assert_response :ok

    close

    travel_to(now) do
      [ "/ben-ong", "/ben-ong/custom", "/ben-ong/money", "/coach-ben" ].each do |path|
        get path
        assert_response :not_found, path
      end
      sign_in_on_web(users(:lisa))
      assert_no_difference("Lesson.count") do
        post "/ben-ong/book", params: { times: [ "2026-12-13T09:00:00+08:00" ], length: 60, location_name: "Kallang" }
      end
      assert_response :not_found
    end
  end

  test "the student still reads their chat with a closed coach, with no box to write in and nothing to block" do
    chat = Conversation.create!(coach_profile: ben, person: users(:lisa))
    Chat::Post.new(chat, sender: users(:lisa), as: "student", text: "Is Tuesday at 5 free?", now: now - 1.day).call
    close
    sign_in_on_web(users(:lisa))

    get "/messages"
    assert_select "a[href='/chat/ben-ong']", count: 1

    get "/chat/ben-ong"
    assert_response :ok
    assert_includes CGI.unescapeHTML(response.body), "Is Tuesday at 5 free?"
    assert_select ".web-chat-blocked p", READ_ONLY
    assert_select "form#chat-write", count: 0
    assert_select "form[action='/chat/ben-ong/block']", count: 0
    assert_select "p.web-chat-reply", count: 0

    assert_no_difference("Message.count") { post "/chat/ben-ong/messages", params: { text: "Hello?" } }
  end

  test "a closed coach's chat page is not found for anyone who has no chat with them" do
    Conversation.create!(coach_profile: ben, person: users(:lisa))
    close

    get "/chat/ben-ong"
    assert_response :not_found, "signed out"
    # Lisa opened the chat and never wrote: there is nothing of hers to read.
    sign_in_on_web(users(:lisa))
    get "/chat/ben-ong"
    assert_response :not_found, "signed in, no message"
  end

  test "a browser the coach signed in on with Google is signed out at its next page and told the account is closed" do
    users(:new_coach).update_columns(google_uid: "g-ben", encrypted_password: nil)
    google = { uid: "g-ben", email: users(:new_coach).email, name: "Ben Ong", hd: nil }
    Identity::GoogleToken.stub(:verify, google) { post "/auth/google", params: { credential: "x" }, as: :json }
    get "/home"
    assert_includes response.body, "Signed in as Ben Ong"

    close
    get "/home"
    assert_response :ok
    assert_select "p#sign-in-error[role=alert]:not([hidden])", CLOSED
    assert_not_includes response.body, "Signed in as"

    # Signing in again with the same Google account starts a new, empty one.
    Identity::GoogleToken.stub(:verify, google) { post "/auth/google", params: { credential: "x", adult: true }, as: :json }
    assert_response :ok
    assert_nil User.find_by!(google_uid: "g-ben").coach_profile
  end

  test "a browser the coach signed in on with a password is signed out, as after any change of password" do
    sign_in_on_web(users(:new_coach))
    get "/home"
    assert_includes response.body, "Signed in as Ben Ong"

    close
    get "/home"
    assert_response :ok
    assert_not_includes response.body, "Signed in as"
    assert_not_includes response.body, "switched off"
    # The password went with the account: it opens nothing.
    sign_in_on_web(users(:new_coach))
    follow_redirect!
    assert_select "p#sign-in-error", "Email or password is not right."
  end
end
