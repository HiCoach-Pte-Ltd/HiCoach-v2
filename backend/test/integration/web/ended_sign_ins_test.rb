require "test_helper"
require_relative "../admin/admin_test_helper"

# The server remembers which browser sign-ins have ended (EndedWebSignIn).
class WebEndedSignInsTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  NAME = "_hicoach_session"

  def lisa = users(:lisa)

  def sign_in_lisa(browser = self)
    browser.post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/home" }
  end

  def signed_in?(browser = self)
    browser.get "/home"
    browser.response.body.include?("Signed in as Lisa Moh")
  end

  # A page asked for with this cookie.
  def signed_in_with?(cookie)
    cookies[NAME] = cookie
    signed_in?
  end

  test "signing out ends the sign-in for good, and only that one" do
    other = open_session
    sign_in_lisa(other)
    sign_in_lisa
    ended = cookies[NAME]
    assert signed_in_with?(ended)

    delete "/auth"
    assert_not signed_in_with?(ended)
    assert signed_in?(other)

    sign_in_lisa
    assert signed_in?
    assert_not signed_in_with?(ended)
  end

  test "signing in again in the same browser ends the sign-in before it" do
    sign_in_lisa
    before = cookies[NAME]
    sign_in_lisa
    now = cookies[NAME]

    assert_not signed_in_with?(before)
    assert signed_in_with?(now)
  end

  test "a sign-in that has ended can't send a form either" do
    sign_in_lisa
    ended = cookies[NAME]
    delete "/auth"
    cookies[NAME] = ended

    assert_no_changes(-> { lisa.reload.encrypted_password }) do
      post "/account/password", params: { current_password: "correct-horse", password: "new-horse-battery" }
      assert_response :redirect
    end
  end

  test "signing out twice, or signed out already, goes through" do
    sign_in_lisa
    ended = cookies[NAME]
    2.times do
      cookies[NAME] = ended
      delete "/auth"
      assert_response :redirect
    end
    delete "/auth"
    assert_response :redirect
    assert_equal 1, EndedWebSignIn.count
  end

  test "the admin panel the same" do
    sign_in_staff
    ended = cookies[NAME]
    get "/admin/chats"
    assert_response :ok

    delete "/admin/sign_in"
    cookies[NAME] = ended
    get "/admin/chats"
    assert_redirected_to "/admin/sign_in"
  end

  test "a staff sign-in ends too when somebody signs in to hicoach.app in the same browser" do
    sign_in_staff
    staff = cookies[NAME]
    sign_in_lisa
    cookies[NAME] = staff
    get "/admin/chats"
    assert_redirected_to "/admin/sign_in"
  end

  test "it is looked up with the person, in one query" do
    sign_in_lisa
    asked = []
    ActiveSupport::Notifications.subscribed(->(*, sql) { asked << sql[:sql] if sql[:name] != "SCHEMA" && sql[:sql].include?("ended_web_sign_ins") }, "sql.active_record") { get "/home" }
    assert_equal 1, asked.size
    assert_match(/FROM "users"/, asked.sole)
  end

  test "the daily clean-up takes those of an account that has since ended all its sign-ins, and those stay refused" do
    travel_to(t("2026-12-12 09:00"))
    sign_in_lisa
    ended = cookies[NAME]
    delete "/auth"
    AllowlistedJwt.sweep
    assert_equal 1, EndedWebSignIn.count

    travel 1.hour
    lisa.update_columns(sign_ins_ended_at: Time.current)
    AllowlistedJwt.sweep
    assert_equal 0, EndedWebSignIn.count
    assert_not signed_in_with?(ended)
  end

  # Another person signs in where a closed account was still signed in: that writes a row after the closing.
  test "the daily clean-up leaves none of a closed account" do
    travel_to(t("2026-12-12 09:00"))
    sign_in_lisa
    ended = cookies[NAME]
    delete "/auth"
    sign_in_lisa
    travel 1.hour
    lisa.with_lock { Identity::Access.shut!(lisa, :closed_at, now: Time.current) }
    travel 1.hour
    post "/auth/password", params: { email: users(:daniel).email, password: "correct-horse", return_to: "/home" }
    assert_equal 2, EndedWebSignIn.where(user_id: lisa.id).count

    AllowlistedJwt.sweep
    assert_equal 0, EndedWebSignIn.where(user_id: lisa.id).count
    assert_not signed_in_with?(ended)
  end
end
