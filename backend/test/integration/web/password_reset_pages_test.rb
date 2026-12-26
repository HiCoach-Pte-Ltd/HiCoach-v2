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

  def emailed_code = ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/]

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

  test "an address breaks after its @ or a dot before it, for large text, and stays the address" do
    ask("sarah.koh@example.sg")
    assert_equal "sarah.<wbr>koh@<wbr>example.sg", css_select(".web-lines strong").sole.inner_html
    assert_equal "sarah.koh@example.sg", css_select(".web-lines strong").sole.text
    get "/account/close"
    assert_select "a[href='mailto:hello@hicoach.app']", text: "hello@hicoach.app"
  end

  test "the emailed code and a new password sign Lisa in, where she came from" do
    ask(LISA)
    assert_select "p[role=status]", /If lisa.moh@example.sg has a HiCoach password, HiCoach emails a code\s+to it. Each code lasts 15 minutes./
    assert_select "input[name=code][autocomplete=one-time-code][inputmode=numeric]:not([maxlength])"
    assert_select "#code-rule", "8 digits. The email can take a few minutes. Look in your spam folder too."
    # So that a phone saves the new password under the email, not under the code.
    assert_select "input[type=email][autocomplete=username][readonly]:not([name])[value=?]", LISA
    assert_select "input[name=password][autocomplete=new-password][minlength='8']"
    assert_select "#password-rule", "8 characters or more."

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
    # For every email, so it says nothing about this one.
    assert_select ".web-lines-quiet p", "Closed your account? No code is sent, because it can't be opened again."
    assert_select "h1", "Set a new password"
    assert_match "If nobody@example.sg has a HiCoach password", css_select(".web-lines p").first.text
    assert_select "p", /No email after a few minutes\?.*write to hello@hicoach\.app\./m
  end

  test "a wrong code and a short password come back to the form with the reason" do
    ask(LISA)
    finish(emailed_code, password: "seven77")
    follow_redirect!
    assert_select "#password-error[role=alert]", "Use a password of 8 characters or more."

    finish(emailed_code == "11111111" ? "22222222" : "11111111")
    assert_redirected_to "/auth/reset?return_to=%2Fhome"
    follow_redirect!
    assert_select "p.web-error[role=alert]", "That code is not right or has run out. Type the one from the newest email, or ask for a new one."
    refute signed_in_as_lisa?
  end

  test "a password too long is said beside its box, and the code typed stays and works" do
    ask(LISA)
    code = emailed_code
    finish(code, password: "网球" * 13) # 26 characters, which the box lets through, and 78 bytes
    follow_redirect!
    assert_select "#password-error[role=alert]", "That password is too long. Use a shorter one."
    assert_select "input[name=password][aria-invalid=true][aria-describedby~=password-error]:not([value])"
    assert_select "p.web-error", 0

    finish(css_select("input[name=code]").sole["value"])
    assert signed_in_as_lisa?
  end

  test "Send a new code is a button that asks again for the same email" do
    ask(LISA)
    assert_select "form[action='/auth/forgot'] input[type=hidden][name=email][value='#{LISA}']"
    assert_select "form[action='/auth/forgot'] button", "Send a new code"
    assert_select ".web-notice", 0
    assert_emails(1) { perform_enqueued_jobs { post "/auth/forgot", params: { email: LISA, return_to: "/home", again: "1" } } }
    follow_redirect!
    assert_select "p.web-notice[role=status]", "Asked again. Only the newest code works."
  end

  test "the page for the code sends a person with no email in hand back to the start" do
    get "/auth/reset"
    assert_redirected_to "/auth/forgot?return_to=%2Fhome"
    finish("12345678")
    assert_redirected_to "/auth/reset?return_to=%2Fhome"
  end

  test "an ask that is refused says why first, and keeps the email that was typed" do
    store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
      EmailCodeLimits::ASKS_AN_EMAIL_A_DAY.times { ask(LISA) }
      post "/auth/forgot", params: { email: LISA, return_to: "/home" }
    end
    assert_redirected_to "/auth/forgot?return_to=%2Fhome"
    follow_redirect!
    assert_select "header.web-head h1", "Forgot your password?"
    assert_select "header.web-head a[href='/home']", "Back"
    assert_select ".web-detail > p.web-error[role=alert]:first-child", "That is the most codes for one email in a day. The newest one works for 15 minutes. After that, try again tomorrow."
    assert_select "form[action='/auth/forgot'] input[name=email][value=?]", LISA
    assert_select "form[action='/auth/forgot'] button.web-button:not(.web-button-secondary)", "Email me a code"

    get "/auth/forgot", params: { return_to: "/home" }
    assert_select "form[action='/auth/forgot'] input[name=email][value=?]", ""
  end

  test "someone who closed the page to read the email types that code without asking for another" do
    get "/auth/forgot"
    assert_select "a", text: "I have a code already", count: 0
    ask(LISA)
    get "/auth/forgot", params: { return_to: "/home" }
    assert_select "a.web-keep[href=?]", "/auth/reset?return_to=%2Fhome", text: "I have a code already"
    get "/auth/reset", params: { return_to: "/home" }
    finish(emailed_code)
    assert signed_in_as_lisa?
  end

  test "Send a new code past the day's limit stays on the page, where the newest code still works" do
    store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
      EmailCodeLimits::ASKS_AN_EMAIL_A_DAY.times { ask(LISA) }
      post "/auth/forgot", params: { email: LISA, return_to: "/home", again: "1" }
      assert_redirected_to "/auth/reset?return_to=%2Fhome"
      follow_redirect!
      assert_select "p.web-error[role=alert]", "That is the most codes for one email in a day. The newest one works for 15 minutes. After that, try again tomorrow."
      finish(emailed_code)
      assert signed_in_as_lisa?
    end
  end

  test "a list where the email, the code or the password should be is refused" do
    post "/auth/forgot", params: { email: [ LISA ] }
    assert_response :bad_request
    assert_no_enqueued_jobs

    ask(LISA)
    post "/auth/reset", params: { code: [ emailed_code ], password: "new-horse-battery" }
    assert_response :bad_request
    post "/auth/reset", params: { code: emailed_code, password: [ "new-horse-battery" ] }
    assert_response :bad_request
    refute signed_in_as_lisa?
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

  # The cookie hicoach.app gave before forgotten password was built: the person, and nothing about
  # their password.
  def use_cookie_from_before(user)
    name = Rails.application.config.session_options.fetch(:key)
    jar = ActionDispatch::Request.new(Rails.application.env_config.dup).cookie_jar
    jar.encrypted[name] = { value: { "session_id" => SecureRandom.hex(16), "user_id" => user.id } }
    cookies[name] = jar[name]
  end

  test "a code pasted with a space, a full stop or an unseen character is the same code" do
    ask(LISA)
    finish("\u200b #{emailed_code.insert(4, " ")}.\n")
    assert signed_in_as_lisa?
  end

  test "a cookie from before this was built signs a password account out once, and it stays in after signing in again" do
    use_cookie_from_before(users(:lisa))
    refute signed_in_as_lisa?

    post "/auth/password", params: { email: LISA, password: "correct-horse", return_to: "/home" }
    assert signed_in_as_lisa?
    assert signed_in_as_lisa?
  end

  test "a cookie from before this was built keeps an account made with Google or Apple signed in" do
    use_cookie_from_before(User.create!(email: "social@example.sg", name: "Social Only", google_uid: "g-9"))
    get "/home"
    assert_includes response.body, "Signed in as Social Only"
  end

  test "the page she came from is kept through every step, a refusal and a new code, to the end" do
    lesson = "/home/lessons/#{lessons(:chloe_today).id}"
    send_form = lambda do |button, **typed|
      form = css_select("main form").find { _1.at_css("button").text.squish == button }
      hidden = form.css("input[type=hidden]").reject { _1["name"] == "authenticity_token" }.to_h { [ _1["name"].to_sym, _1["value"] ] }
      perform_enqueued_jobs { post form["action"], params: { **hidden, **typed } }
    end
    get "/auth/forgot", params: { return_to: lesson }
    assert_select "header.web-head a[href='#{lesson}']", "Back"
    send_form.("Email me a code", email: LISA)
    follow_redirect!
    assert_select "header.web-head a[href=?]", "/auth/forgot?return_to=#{CGI.escape(lesson)}", text: "Use another email"
    send_form.("Send a new code")
    follow_redirect!
    send_form.("Set password and sign in", code: emailed_code, password: "short")
    follow_redirect!
    send_form.("Set password and sign in", code: emailed_code, password: "new-horse-battery")
    assert_redirected_to lesson
  end
end
