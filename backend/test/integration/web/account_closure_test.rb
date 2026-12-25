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

  test "Account has the way in, and signed out the page says how to close an account, with the sign-in buttons" do
    post PATH, params: { confirm: "CLOSE" }
    assert_redirected_to PATH
    assert_nil sarah.reload.closed_at

    # Google Play publishes this address, and asks for the app's name, the steps, and what is deleted and kept.
    get PATH
    assert_response :ok
    assert_select "h1", "Close your HiCoach account"
    assert_equal [ "How to close it", "Sign in", "What closing does", "What HiCoach keeps" ], css_select("h2").map { _1.text.strip }
    assert_includes response.body, "your lessons and money records for 7 years"
    assert_select "section[aria-labelledby=close-does] p", "A student's or parent's unused credit ends, and nothing is paid back. You see how much before you confirm."
    assert_select "a[href='mailto:hello@hicoach.app']"

    # After a slip in the password too, signing in goes on to the page itself.
    assert_select "form[action='/auth/password'] input[name='return_to'][value=?]", PATH
    post "/auth/password", params: { email: sarah.email, password: "wrong", return_to: PATH }
    assert_redirected_to PATH
    follow_redirect!
    assert_includes response.body, "Email or password is not right."

    sign_in_on_web(sarah)
    get PATH
    assert_select "h1", "Close your account"
    get "/account"
    assert_select "a[href='/account/close']", "Close your account"
  end

  test "credit kept for a request opens that request's page" do
    give_credit(sarah, 60)
    asked = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"), status: "waiting_for_coach")
    sign_in_on_web(sarah)
    get "/account/close"
    assert_select "a[href=?]", "/home/lessons/#{asked.id}"
    get "/home/lessons/#{asked.id}"
    assert_response :ok
    assert_select "button", "Take back request"
  end

  test "with things outstanding the page lists them, with where each is dealt with, and has no word to type" do
    # Unused credit stops the closing only here: her coach can't be booked, and staff couldn't write to this address.
    lisa = users(:lisa)
    lisa.update!(email: "lisa.k@privaterelay.appleid.com")
    give_credit(lisa, 180, coach_profile: coach_profiles(:mei))
    coach_profiles(:mei).user.update!(switched_off_at: Time.current)
    sign_in_on_web(lisa)
    get PATH
    assert_response :ok
    assert_select "h1", "Close your account"
    assert_select "h2", "Finish these first"
    assert_select ".web-rows-list li", minimum: 3
    # Each row opens the page where it is finished.
    assert_select ".web-rows-list li:first-child a[href='/home']" do
      assert_select ".web-cost-when", "You still have 3 h of credit with Mei Tan."
      assert_select ".web-cost", "Use it first, or write to hello@hicoach.app. Closing gives nothing up and pays nothing back."
      # In large text on a small phone the address breaks after its "@", not in "app".
      assert_includes css_select(".web-cost").first.inner_html, "hello@<wbr>hicoach.app"
    end
    assert_select ".web-rows-list a[href='/lessons'] .web-cost", "Lessons. End each weekly lesson first."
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

  test "money owed opens the card page; what has no page here, a wait or a coach's screen, is plain text" do
    ben = users(:new_coach)
    ben.update!(password: "correct-horse", roles: %w[coach student])
    create_confirmed(learner: :sarah_koh, coach_profile: coach_profiles(:new_coach), starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00"))
    UnpaidCharge.create!(lesson: create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-01 10:00"), ends_at: t("2026-12-01 11:00"), status: "completed"),
                         payer: ben, amount_cents: 8000, reason: "issuer_declined")
    create_confirmed(learner: :sarah_koh, payer: ben, starts_at: t("2026-12-12 07:00"), ends_at: t("2026-12-12 08:00"), status: "completed")
    sign_in_on_web(ben)
    get PATH
    assert_select ".web-rows-list li", 3
    assert_select ".web-rows-list li a", 1
    assert_select ".web-rows-list li a[href='/account/card'] .web-cost-when", "You still owe S$80."
    assert_select ".web-rows-list li .web-cost-when", "You have 1 lesson still to come."
    assert_select ".web-rows-list li .web-cost-when", "A lesson or class you booked ended less than 48 hours ago."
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

  test "the word closes the account: the browser is signed out and told so, and Google starts a new account" do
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
    assert_select "h1", "Close your HiCoach account"

    # The same Google account starts a new account with nothing in it.
    sarah.update_columns(google_uid: "g-sarah")
    Identity::GoogleToken.stub(:verify, { uid: "g-sarah", email: sarah.email, name: "Sarah Koh", hd: nil }) do
      post "/auth/google", params: { credential: "x", adult: true }, as: :json
    end
    assert_response :ok
    assert_equal [ [], nil ], User.find_by!(google_uid: "g-sarah").then { [ _1.roles, _1.closed_at ] }
  end

  test "unused credit: the page says what becomes of it, and the word closes the account" do
    sign_in_on_web(sarah)
    give_credit(sarah, 180, source: "waiver")
    get PATH
    assert_select "section[aria-labelledby=close-credit] p", "You lose 3 h of tennis credit with Daniel Reyes. Nothing is paid back."
    assert_select "h2", text: "Finish these first", count: 0
    assert_select "form[action='/account/close']", /Closing can't be undone, and you lose 3 h of credit\./
    seen = css_select("form[action='/account/close'] input[name=credit]").sole["value"]

    # A page opened before HiCoach showed it, and one read before more credit came.
    post PATH, params: { confirm: "CLOSE" }
    assert_nil sarah.reload.closed_at
    give_credit(sarah, 60, source: "waiver")
    post PATH, params: { confirm: "CLOSE", credit: seen }
    follow_redirect!
    assert_select "p.web-error[role=alert]", "Your unused credit has changed. Read what becomes of it, then type CLOSE again."
    assert_nil sarah.reload.closed_at

    post PATH, params: { confirm: "CLOSE", credit: css_select("input[name=credit]").sole["value"] }
    assert_redirected_to "/home"
    assert sarah.reload.closed_at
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
