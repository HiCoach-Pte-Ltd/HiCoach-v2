require "test_helper"
require "minitest/mock"

# "Close your account" on hicoach.app/account/close (spec, "A student or parent who leaves";
# Identity::CloseAccount has the rules). Lisa pays for Chloe's weekly lessons; Sarah Koh has nothing
# booked. It is Sat 12 Dec 2026, 8:45 am.
class WebAccountClosureTest < ActionDispatch::IntegrationTest
  PATH = "/account/close".freeze

  setup do
    travel_to t("2026-12-12 08:45")
    sarah.update!(password: "correct-horse")
  end

  def sarah = users(:sarah_koh)
  def sign_in_on_web(user) = post("/auth/password", params: { email: user.email, password: "correct-horse", return_to: "/account" })

  test "Account has the way in, and signed out the page goes to Account's sign-in buttons" do
    get PATH
    assert_redirected_to "/account"
    post PATH, params: { confirm: "CLOSE" }
    assert_redirected_to "/account"
    assert_nil sarah.reload.closed_at

    sign_in_on_web(sarah)
    get "/account"
    assert_select "a[href='/account/close']", "Close your account"
  end

  test "with things outstanding the page lists them, with where each is dealt with, and has no word to type" do
    give_credit(users(:lisa), 180)
    sign_in_on_web(users(:lisa))
    get PATH
    assert_response :ok
    assert_select "h1", "Close your account"
    assert_select "h2", "Finish these first"
    assert_select ".web-cost-rows li", minimum: 3
    assert_select ".web-cost-rows li:first-child .web-cost-when", "You still have 3 h of credit with Daniel Reyes."
    assert_select ".web-cost-rows li:first-child .web-cost", "Use it first, or write to hello@hicoach.app. Closing gives nothing up and pays nothing back."
    assert_select "h2", "What closing does"
    assert_select "h2", "What HiCoach keeps"
    assert_select "form[action='/account/close']", count: 0
    assert_select "a[href='/account']", "Keep my account"

    post PATH, params: { confirm: "CLOSE" }
    assert_redirected_to PATH
    follow_redirect!
    assert_select "p.web-error[role=alert]", "Something is still outstanding, so your account can't be closed yet."
    assert_nil users(:lisa).reload.closed_at
  end

  test "the wrong word is said by its field and closes nothing" do
    sign_in_on_web(sarah)
    get PATH
    assert_select "form[action='/account/close'] label[for=close-word]", "Type CLOSE to confirm"
    assert_select "form[action='/account/close'] button", "Close my account"
    assert_select "h2", text: "Finish these first", count: 0

    post PATH, params: { confirm: "yes" }
    assert_redirected_to PATH
    follow_redirect!
    # The field is under every section of the page, so the page opens at it.
    assert_select "#close-word[autofocus][aria-invalid=true][aria-describedby=close-word-error]"
    assert_select "#close-word-error[role=alert]", "Type CLOSE to close your account."
    assert_nil sarah.reload.closed_at
  end

  test "the word closes the account: the browser is signed out, told so, and can't sign in again" do
    sign_in_on_web(sarah)
    post PATH, params: { confirm: "close" }
    assert_redirected_to "/home"
    follow_redirect!
    assert_select "p.web-notice[role=status]", "Your HiCoach account is closed."
    assert_select "h1", "Your lessons"
    assert sarah.reload.closed_at

    get "/account"
    assert_select "a[href='/account/close']", count: 0, text: "Close your account"
    get PATH
    assert_redirected_to "/account"

    # A Google sign-in to the closed account is told why it can't be used, by the sign-in buttons.
    sarah.update_columns(google_uid: "g-sarah")
    Identity::GoogleToken.stub(:verify, { uid: "g-sarah", email: sarah.email, name: "Sarah Koh", hd: nil }) do
      post "/auth/google", params: { credential: "x" }, as: :json
    end
    assert_equal [ 422, { "error" => "This account has been closed. Write to hello@hicoach.app if you have a question about it." } ],
                 [ response.status, response.parsed_body ]
  end

  test "another browser the person was signed in on is signed out at its next page" do
    other = open_session
    other.post "/auth/password", params: { email: sarah.email, password: "correct-horse", return_to: "/account" }
    other.get "/account"
    other.assert_select "a[href='/account/close']"

    sign_in_on_web(sarah)
    post PATH, params: { confirm: "CLOSE" }

    other.get "/account"
    other.assert_select "a[href='/account/close']", count: 0
    other.assert_select ".web-sign-in h2", "Sign in"
  end
end
