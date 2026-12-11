require "test_helper"

# Forgotten password on the student pages: hicoach.app/auth/forgot, then hicoach.app/auth/reset.
class WebPasswordResetPagesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  LISA = "lisa.moh@example.sg".freeze

  setup { ActionMailer::Base.deliveries.clear }

  def ask(email)
    perform_enqueued_jobs { post "/auth/forgot", params: { email: email, return_to: "/home" } }
    assert_redirected_to "/auth/reset?return_to=%2Fhome"
    follow_redirect!
  end

  def emailed_code = ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{6}$/]

  def finish(code, password: "new-horse-battery")
    post "/auth/reset", params: { code: code, password: password, return_to: "/home" }
  end

  def signed_in_as_lisa?
    get "/home"
    response.body.include?("Signed in as Lisa Moh")
  end

  test "the email sign-in form leads to the page that asks for the email" do
    get "/home"
    assert_select "a[href=?]", "/auth/forgot?return_to=%2Fhome", text: "Forgot password?"

    get "/auth/forgot", params: { return_to: "/home" }
    assert_response :ok
    assert_select "h1", "Forgot your password?"
    assert_select "form[action='/auth/forgot'] input[type=email][name=email][required]"
    assert_select "form[action='/auth/forgot'] input[name=return_to][value='/home']", count: 1
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
  end

  test "the emailed code and a new password sign Lisa in, where she came from" do
    ask(LISA)
    assert_select "p[role=status]", /If lisa.moh@example.sg has a HiCoach password, a code is on its way\s+to it. The code lasts 15 minutes./
    assert_select "input[name=code][autocomplete=one-time-code]"
    assert_select "input[name=password][autocomplete=new-password][minlength='6']"

    finish(emailed_code)
    assert_redirected_to "/home"
    assert signed_in_as_lisa?

    delete "/auth"
    post "/auth/password", params: { email: LISA, password: "correct-horse", return_to: "/home" }
    refute signed_in_as_lisa?
    post "/auth/password", params: { email: LISA, password: "new-horse-battery", return_to: "/home" }
    assert signed_in_as_lisa?
  end

  test "an email with no account sees the same page, and nothing is sent" do
    assert_no_emails { ask("nobody@example.sg") }
    assert_select "h1", "Set a new password"
    assert_includes response.body, "If <strong>nobody@example.sg</strong> has a HiCoach password"
  end

  test "a wrong code and a short password come back to the form with the reason" do
    ask(LISA)
    finish(emailed_code, password: "short")
    follow_redirect!
    assert_select "p.web-error[role=alert]", "Use a password of 6 to 128 characters."

    finish(emailed_code == "111111" ? "222222" : "111111")
    assert_redirected_to "/auth/reset?return_to=%2Fhome"
    follow_redirect!
    assert_select "p.web-error[role=alert]", "That code is not right or has run out. Ask for a new one."
    refute signed_in_as_lisa?
  end

  test "Send a new code is a button that asks again for the same email" do
    ask(LISA)
    assert_select "form[action='/auth/forgot'] input[type=hidden][name=email][value='#{LISA}']"
    assert_select "form[action='/auth/forgot'] button", "Send a new code"
    assert_emails(1) { ask(LISA) }
  end

  test "the page for the code sends a person with no email in hand back to the start" do
    get "/auth/reset"
    assert_redirected_to "/auth/forgot?return_to=%2F"
    finish("123456")
    assert_redirected_to "/auth/reset?return_to=%2Fhome"
  end

  test "a browser that was signed in before the reset is signed out by it" do
    old_browser = open_session
    old_browser.post "/auth/password", params: { email: LISA, password: "correct-horse", return_to: "/home" }
    old_browser.get "/home"
    assert_includes old_browser.response.body, "Signed in as Lisa Moh"

    ask(LISA)
    finish(emailed_code)
    assert signed_in_as_lisa?

    old_browser.get "/home"
    refute_includes old_browser.response.body, "Signed in as Lisa Moh"
    assert_includes old_browser.response.body, "Sign in to see your lessons"
  end
end
