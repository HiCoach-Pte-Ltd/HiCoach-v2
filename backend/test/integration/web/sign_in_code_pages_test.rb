require "test_helper"
require "minitest/mock"

# A Google or Apple sign-in on the student pages for an account moved from v1 under another email:
# the sign-in page asks for a code (POST /auth/code) and hicoach.app/auth/confirm takes it.
class WebSignInCodePagesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  TOM = "tom@oldclub.example".freeze
  ENDED = "That sign-in has ended. Sign in with Google or Apple again.".freeze

  setup do
    ActionMailer::Base.deliveries.clear
    @tom = User.create!(email: TOM, name: "Tom Lee", password: "from-v1-password", whatsapp_number: "+6591230010",
                        v1_google_uid: "g-tom", v1_apple_uid: "a-tom")
  end

  def google(claims)
    Identity::GoogleToken.stub(:verify, { name: "Tom", hd: nil }.merge(claims)) do
      post "/auth/google", params: { credential: "x" }, as: :json
    end
  end

  # What the sign-in page does when it is told a code is needed: posts its hidden form.
  def ask
    perform_enqueued_jobs { post "/auth/code", params: { return_to: "/home" } }
  end

  # Tom's Google sign-in under another email, up to the page that takes the code.
  def tom_asks
    google(uid: "g-tom", email: "tom.lee@newmail.example")
    assert_equal({ "code_needed" => true }, response.parsed_body)
    ask
    assert_redirected_to "/auth/confirm?return_to=%2Fhome"
    follow_redirect!
  end

  def emailed_code = ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/]

  def finish(code) = post("/auth/confirm", params: { code: code, return_to: "/home" })

  def signed_in_as_tom?
    get "/home"
    response.body.include?("Signed in as Tom Lee")
  end

  test "with Google's or Apple's keys out of reach the page says which sign-in isn't available" do
    down = ->(*, **) { raise Identity::ProviderUnavailable }
    Identity::GoogleToken.stub(:verify, down) { post "/auth/google", params: { credential: "x" }, as: :json }
    assert_equal "Google sign-in isn't available right now. Try again in a minute.", response.parsed_body["error"]
    Identity::AppleToken.stub(:verify, down) { post "/auth/apple", params: { id_token: "x" }, as: :json }
    assert_equal "Apple sign-in isn't available right now. Try again in a minute.", response.parsed_body["error"]
  end

  test "the sign-in form carries the hidden form that asks for a code, back to the same page" do
    get "/home"
    assert_select "form#sign-in-code[action='/auth/code'][hidden] input[type=hidden][name=return_to][value='/home']", count: 1
    assert_includes response.body, 'if (j.code_needed) { document.getElementById("sign-in-code").submit(); return; }'
  end

  test "the kept id and the account's email sign Tom in straight away" do
    google(uid: "g-tom", email: TOM)
    assert_equal({ "ok" => true }, response.parsed_body)
    assert signed_in_as_tom?
    assert_equal "g-tom", @tom.reload.google_uid
    assert_no_emails
  end

  test "under another email Tom is not signed in; the emailed code on the page signs him in, where he came from" do
    assert_no_difference("User.count") { tom_asks }
    assert_response :ok
    assert_equal [ TOM ], ActionMailer::Base.deliveries.last.to
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
    assert_select "title", "Enter your code · HiCoach"
    assert_select "h1", "Enter the code from your email"
    assert_select "p[role=status]", /Your Google account is linked to a HiCoach account under another email address.\s+HiCoach emails a code to t•••@o•••.example.\s+Each code lasts 15 minutes./
    assert_select "p", /You do this once. After that, Google signs you in straight away.\s+Can't open that inbox\? Go back and sign in with your email and password,\s+or write to hello@hicoach.app./
    # For someone new whose Google account v1 held for another person: the way on, in words.
    assert_select "p", /New to HiCoach, and that address isn't yours\?\s+Go back and start with a different Google or Apple account./
    # Back, in the band, is a button: it also drops the waiting sign-in from this browser.
    assert_select "header.web-head form[action='/auth/confirm'] input[name=_method][value=delete]", count: 1
    assert_select "header.web-head form[action='/auth/confirm'] input[name=return_to][value='/home']", count: 1
    assert_select "header.web-head form[action='/auth/confirm'] button[type=submit]", "Back"
    assert_select "form.web-form[action='/auth/confirm'] input[name=code][required][autocomplete=one-time-code][inputmode=numeric]:not([maxlength])[aria-describedby=code-rule]"
    assert_select "#code-rule", "8 digits. The email can take a few minutes. Look in your spam folder too."
    assert_select "form.web-form[action='/auth/confirm'] button[type=submit]", "Sign in"
    assert_select "form.web-form[action='/auth/confirm'] input[name=return_to][value='/home']", count: 1
    refute_includes response.body, TOM
    refute_includes response.body, "oldclub"
    refute signed_in_as_tom?

    finish(emailed_code)
    assert_redirected_to "/home"
    assert signed_in_as_tom?
    assert_equal "g-tom", @tom.reload.google_uid

    # Next time Google signs him in with no code.
    delete "/auth"
    google(uid: "g-tom", email: "tom.lee@newmail.example")
    assert_equal({ "ok" => true }, response.parsed_body)
    assert signed_in_as_tom?
  end

  test "an Apple sign-in names Apple on the page and in the email" do
    Identity::AppleToken.stub(:verify, { uid: "a-tom", email: nil }) { post "/auth/apple", params: { id_token: "x" }, as: :json }
    assert_equal({ "code_needed" => true }, response.parsed_body)
    ask
    follow_redirect!
    assert_select "p[role=status]", /Your Apple account is linked to a HiCoach account under another email address./
    assert_equal "Your code to sign in to HiCoach with Apple", ActionMailer::Base.deliveries.last.subject
    finish(emailed_code)
    assert signed_in_as_tom?
    assert_equal "a-tom", @tom.reload.apple_uid
  end

  test "a wrong code comes back to the page with the reason, and nobody is signed in" do
    tom_asks
    finish(emailed_code == "11111111" ? "22222222" : "11111111")
    assert_redirected_to "/auth/confirm?return_to=%2Fhome"
    follow_redirect!
    assert_select "p#code-error[role=alert]", "That code is not right or has run out. Type the one from the newest email, or ask for a new one."
    assert_select "input[name=code][aria-invalid=true][aria-describedby='code-error code-rule']"
    refute signed_in_as_tom?
    assert_nil @tom.reload.google_uid
  end

  test "Send a new code is a button that emails another code" do
    tom_asks
    assert_select "form[action='/auth/code'] button[type=submit]", "Send a new code"
    assert_select ".web-notice", 0
    post "/auth/code", params: { return_to: "/home", again: "1" }
    follow_redirect!
    assert_select "p.web-notice[role=status]", "A new code is on its way. Only the newest code works."
    assert_select "form[action='/auth/code'] input[name=return_to][value='/home']", count: 1
    older = emailed_code
    assert_emails(1) { ask }
    skip "the two codes came out the same" if older == emailed_code

    finish(older)
    refute signed_in_as_tom?
    finish(emailed_code)
    assert signed_in_as_tom?
  end

  test "with no sign-in waiting, the page and both forms go back where the person came from, and nothing is emailed" do
    get "/auth/confirm", params: { return_to: "/home" }
    assert_redirected_to "/home"
    assert_no_emails { ask }
    assert_redirected_to "/home"
    finish("12345678")
    assert_redirected_to "/home"
    assert_nil flash[:sign_in_error]
  end

  test "a sign-in that waited over 30 minutes goes back to sign in again, and says why" do
    tom_asks
    code = emailed_code
    travel(31.minutes) do
      finish(code)
      assert_redirected_to "/home"
      follow_redirect!
      assert_select "p#sign-in-error[role=alert]", ENDED
      assert_nil @tom.reload.google_uid
    end
  end

  # The sign-in waits in this browser's cookie. On a shared computer the next person must find it useless.
  def assert_nothing_waiting
    get "/auth/confirm", params: { return_to: "/home" }
    assert_redirected_to "/home"
    assert_no_emails { ask }
    assert_redirected_to "/home"
  end

  # Tom finishes the same Google sign-in in the app, on his phone.
  def tom_finishes_on_his_phone
    phone = open_session
    Identity::GoogleToken.stub(:verify, { uid: "g-tom", email: "tom.lee@newmail.example", name: "Tom", hd: nil }) do
      phone.post "/api/v1/sessions/google", params: { id_token: "x" }, as: :json
    end
    note = phone.response.parsed_body.dig("error", "confirmation")
    perform_enqueued_jobs { phone.post "/api/v1/sign_in_codes", params: { confirmation: note }, as: :json }
    emailed_code.tap do |code|
      phone.post "/api/v1/sign_in_codes/finish", params: { confirmation: note, code: code }, as: :json
      assert_equal 201, phone.response.status
    end
  end

  test "a sign-in left on a shared computer opens nothing once Tom has finished elsewhere: no code, a wrong code or the code that worked" do
    [ "", "00000000", :the_code_that_worked ].each do |tried|
      @tom.update_columns(google_uid: nil)
      tom_asks # at the library, where he gives up
      code = tom_finishes_on_his_phone

      # The next person at the library.
      finish(tried == :the_code_that_worked ? code : tried)
      assert_redirected_to "/home"
      follow_redirect!
      assert_select "p#sign-in-error[role=alert]", ENDED
      refute_includes response.body, "Signed in as"
      refute signed_in_as_tom?
      assert_nothing_waiting
    end
  end

  test "once Tom has finished elsewhere the page left open no longer shows, and shows no part of his address" do
    tom_asks
    tom_finishes_on_his_phone

    get "/auth/confirm", params: { return_to: "/home" }
    assert_redirected_to "/home"
    follow_redirect!
    refute_includes response.body, "t•••@o•••"
    assert_select "p#sign-in-error[role=alert]", ENDED
    assert_nothing_waiting
  end

  test "Back drops the waiting sign-in: the page and the code are then no use in this browser" do
    tom_asks
    code = emailed_code
    delete "/auth/confirm", params: { return_to: "/home" }
    assert_redirected_to "/home"
    assert_nil flash[:sign_in_error]

    assert_nothing_waiting
    finish(code)
    assert_redirected_to "/home"
    refute signed_in_as_tom?
    assert_nil @tom.reload.google_uid
  end

  test "starting another sign-in drops the waiting one, whatever comes of it" do
    wrong_password = -> { post "/auth/password", params: { email: TOM, password: "not-it", return_to: "/home" } }
    refused_google = -> { Identity::GoogleToken.stub(:verify, ->(*) { raise Identity::InvalidToken }) { post "/auth/google", params: { credential: "x" }, as: :json } }
    refused_apple = -> { Identity::AppleToken.stub(:verify, ->(*) { raise Identity::InvalidToken }) { post "/auth/apple", params: { id_token: "x" }, as: :json } }
    [ wrong_password, refused_google, refused_apple ].each do |another|
      tom_asks
      another.call
      assert_nothing_waiting
    end
  end

  test "signing in another way drops the waiting sign-in too" do
    tom_asks
    post "/auth/password", params: { email: TOM, password: "from-v1-password", return_to: "/home" }
    assert signed_in_as_tom?
    assert_nothing_waiting
    assert_nil @tom.reload.google_uid
  end

  test "after the code has signed Tom in, nothing is left waiting in the browser" do
    tom_asks
    finish(emailed_code)
    assert signed_in_as_tom?
    assert_nothing_waiting
  end

  test "a list where the code should be is refused" do
    tom_asks
    post "/auth/confirm", params: { code: [ emailed_code ] }
    assert_response :bad_request
    refute signed_in_as_tom?
  end

  test "a return address on another site is ignored" do
    tom_asks
    post "/auth/confirm", params: { code: emailed_code, return_to: "//evil.example" }
    assert_redirected_to "/home"
  end

  test "a sign-in that can't be matched to one account says so on the sign-in form, for Google and for Apple" do
    User.create!(email: "chloe@oldclub.example", name: "Chloe Moh", v1_google_uid: "g-tom", v1_apple_uid: "a-tom")
    message = "HiCoach can't match this sign-in to one account. Sign in with your email and password. \"Forgot password?\" sets a new one. " \
              "New to HiCoach? Start with a different Google or Apple account."

    assert_no_difference("User.count") { google(uid: "g-tom", email: "tom.lee@newmail.example") }
    assert_equal [ 422, message ], [ response.status, response.parsed_body["error"] ]
    Identity::AppleToken.stub(:verify, { uid: "a-tom", email: nil }) { post "/auth/apple", params: { id_token: "x" }, as: :json }
    assert_equal [ 422, message ], [ response.status, response.parsed_body["error"] ]

    assert_no_emails { ask }
    assert_redirected_to "/home"
  end

  test "the Google token the page sends is kept out of the log" do
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log, level: :debug)
    Rails.logger.broadcast_to(logger)
    post "/auth/google", params: { credential: "not-a-token-but-private" }, as: :json
    Rails.logger.stop_broadcasting_to(logger)

    assert_includes log.string, "Web::SessionsController#google", "the log was being read"
    refute_includes log.string, "not-a-token-but-private"
  end

  test "the app and hicoach.app share the count of codes for one account" do
    store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
      Identity::GoogleToken.stub(:verify, { uid: "g-tom", email: "tom.lee@newmail.example", name: "Tom", hd: nil }) do
        post "/api/v1/sessions/google", params: { id_token: "x" }, as: :json
      end
      note = response.parsed_body.dig("error", "confirmation")
      3.times { post "/api/v1/sign_in_codes", params: { confirmation: note }, as: :json }
      assert_response :accepted

      google(uid: "g-tom", email: "tom.lee@newmail.example")
      2.times { ask }
      assert_redirected_to "/auth/confirm?return_to=%2Fhome"
      ask
      follow_redirect!
      assert_select "p.web-error[role=alert]", "That is the most codes for one email in a day. The newest one works for 15 minutes. After that, try again tomorrow."
      post "/api/v1/sign_in_codes", params: { confirmation: note }, as: :json
      assert_response :too_many_requests
    end
  end
end
