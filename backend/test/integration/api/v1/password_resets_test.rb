require "test_helper"
require "minitest/mock"

# Forgotten password in the app (spec, "Forgotten password"): a code by email, then the code with a
# new password.
class Api::V1::PasswordResetsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include ActionCable::TestHelper

  DANIEL = "daniel@example.sg".freeze

  setup { ActionMailer::Base.deliveries.clear }

  # Asks for a code and does the queued work. Returns the status and the answer.
  def ask(email)
    perform_enqueued_jobs { post "/api/v1/password_resets", params: { email: email }, as: :json }
    [ response.status, response.parsed_body ]
  end

  # The eight digits in the newest email, which must be to this address.
  def emailed_code(to: DANIEL)
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ to ], mail.to
    mail.text_part.body.to_s[/^\d{8}$/]
  end

  # A code that is not the one in the email.
  def wrong_code = emailed_code == "11111111" ? "22222222" : "11111111"

  def finish(code, password: "new-horse-battery", email: DANIEL, from: nil)
    post "/api/v1/password_resets/finish", params: { email: email, code: code, password: password }, as: :json,
                                           env: { "REMOTE_ADDR" => from }.compact
  end

  def signs_in?(password)
    post "/api/v1/sessions", params: { email: DANIEL, password: password }, as: :json
    response.status == 201
  end

  def assert_refused(code)
    assert_equal [ 422, code ], [ response.status, response.parsed_body.dig("error", "code") ]
  end

  # Request limits count in the cache, and tests run with none: this gives the block a real one.
  def with_counting(&)
    store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }, &)
  end

  test "a new password ends a sign-in that using the app has kept past its first 30 days" do
    post "/api/v1/sessions", params: { email: DANIEL, password: "correct-horse" }, as: :json
    headers = { "Authorization" => "Bearer #{response.parsed_body["token"]}" }
    2.times do
      travel 20.days
      get "/api/v1/me", headers: headers
    end
    assert_response :ok

    ask(DANIEL)
    finish(emailed_code)
    assert_response :created
    get "/api/v1/me", headers: headers
    assert_equal 401, response.status
    assert_equal Api::V1::BaseController::NEW_PASSWORD, response.parsed_body.dig("error", "message")
  end

  test "the right code sets the password, signs the person in and ends every session they had" do
    # On two phones.
    old_tokens = Array.new(2) { sign_in(:daniel) }
    assert_equal [ 202, { "code_digits" => 8, "code_lasts_minutes" => 15, "password_min_length" => 8 } ], ask("  Daniel@Example.SG ")
    assert_emails 1

    finish(emailed_code)
    assert_response :created
    assert_equal users(:daniel).id, response.parsed_body.dig("user", "id")
    get "/api/v1/me", headers: bearer(response.parsed_body.fetch("token"))
    assert_response :ok

    old_tokens.each do |old_token|
      get "/api/v1/me", headers: bearer(old_token)
      assert_response :unauthorized
    end
    refute signs_in?("correct-horse")
    assert signs_in?("new-horse-battery")
  end

  test "a new password closes the live chat connections the person has open; a wrong code closes none" do
    ask(DANIEL)
    code = emailed_code
    connections = "action_cable/#{users(:daniel).to_gid_param}"
    assert_no_broadcasts(connections) { finish(wrong_code) }
    assert_broadcast_on(connections, type: "disconnect", reconnect: false) { finish(code) }
    assert_response :created
  end

  test "a live chat connection that can't be closed doesn't stop the new password" do
    ask(DANIEL)
    ActionCable.server.stub(:remote_connections, -> { raise "no cable" }) { finish(emailed_code) }
    assert_response :created
    assert signs_in?("new-horse-battery")
  end

  test "the email holds the code, until when it works and what to do if it wasn't asked for, and no link" do
    travel_to(t("2026-12-12 08:45")) { ask(DANIEL) }
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ "Your code to set a new HiCoach password", "HiCoach <no-reply@hicoach.app>" ], [ mail.subject, mail[:from].value ]
    [ mail.text_part, mail.html_part ].each do |part|
      text = part.body.to_s
      assert_includes text, "Hi Daniel,"
      assert_includes text, emailed_code
      assert_includes text, "It works once, until 9:00 am. If you asked more than once, only the code from the newest email works. HiCoach will never ask you for this code."
      assert_includes text, "If you didn't ask for this, ignore this email."
      refute_match(%r{https?://|href}, text)
    end
  end

  test "a reset stands and signs the person in when the password-changed email can't be queued" do
    ask(DANIEL)
    code = emailed_code
    failing = Minitest::Mock.new
    failing.expect(:deliver_later, nil) { raise ActiveRecord::ConnectionNotEstablished }
    CodeMailer.stub(:password_changed, failing) { finish(code) }
    assert_equal 201, response.status
    assert response.parsed_body["token"].present?
    assert signs_in?("new-horse-battery")
  end

  test "after a reset the account's address is told the password was changed, with no code and no link" do
    ask(DANIEL)
    code = emailed_code
    assert_emails(1) { perform_enqueued_jobs { finish(code) } }
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ [ DANIEL ], "Your HiCoach password was changed" ], [ mail.to, mail.subject ]
    [ mail.text_part, mail.html_part ].each do |part|
      text = part.body.to_s
      assert_includes text, "Hi Daniel,"
      assert_includes text, "Your HiCoach password was changed"
      assert_includes text, "If this wasn't you, set a new password"
      refute_includes text, code
      refute_match(%r{https?://|href}, text)
    end

    # A try that fails tells nobody anything.
    ask(DANIEL)
    assert_no_emails { perform_enqueued_jobs { finish(wrong_code) } }
  end

  # The answer to a try, and the database work it took (the SQL, without its values).
  def try_code(email)
    sql = []
    note = ->(*, payload) { sql << payload[:sql] }
    ActiveSupport::Notifications.subscribed(note, "sql.active_record") { finish("00000000", email: email) }
    [ response.status, response.parsed_body, sql ]
  end

  test "an email with no account gets the same answer and no email, and a try at its code looks the same too" do
    known = ask(DANIEL)
    assert_no_emails { assert_equal known, ask("nobody@example.sg") }

    # Seven tries each: wrong five times, then burned. Same answers, same work, every time.
    7.times { assert_equal try_code(DANIEL), try_code("nobody@example.sg") }
    assert_refused "invalid_code"
    assert_not User.exists?(email: "nobody@example.sg")
  end

  test "an account made with Google or Apple has no password to reset: nothing is sent and none is set" do
    social = User.create!(email: "social@example.sg", name: "Social Only", google_uid: "g-9")
    known = ask(DANIEL)
    assert_no_emails { assert_equal known, ask("social@example.sg") }

    assert_equal try_code(DANIEL), try_code("social@example.sg")
    assert_nil social.reload.encrypted_password
  end

  # The import leaves out a password v2 can't read (Import::V1::People, password_not_carried).
  def moved_without_password(email: "mei.lin@example.sg", **attributes)
    User.create!(email: email, name: "Mei Lin", roles: %w[student], **attributes).tap do |user|
      V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, v2_table: "users", v2_id: user.id)
    end
  end

  test "an account moved without its password sets one with a code, once, and is told" do
    mei = moved_without_password(v1_google_uid: "g-kept")
    assert_equal ask("nobody@example.sg"), ask(mei.email)
    code = emailed_code(to: mei.email)

    assert_emails(1) { perform_enqueued_jobs { finish(code, email: mei.email) } }
    assert_response :created
    assert_equal mei.id, response.parsed_body.dig("user", "id")
    assert_equal [ [ mei.email ], "Your HiCoach password was changed" ], ActionMailer::Base.deliveries.last.then { [ _1.to, _1.subject ] }

    finish(code, email: mei.email, password: "another-battery")
    assert_refused "invalid_code"

    # Google and Apple linked afterwards open the same account, and the password still does.
    claims = { uid: "g-new", email: mei.email, name: "Mei Lin" }
    assert_raises(Identity::SocialLogin::PasswordNeeded) { Identity::SocialLogin.google(claims) }
    assert_equal mei, Identity::SocialLogin.google(claims, password: "new-horse-battery")
    assert_equal mei, Identity::SocialLogin.apple({ uid: "a-new", email: mei.email }, name: nil)
    assert_equal mei, Identity::PasswordLogin.call(email: mei.email, password: "new-horse-battery")
  end

  test "a code for an account moved without its password runs out after 15 minutes" do
    mei = moved_without_password
    ask(mei.email)
    code = emailed_code(to: mei.email)
    travel(15.minutes + 1.second) { finish(code, email: mei.email) }
    assert_refused "invalid_code"
    assert_empty mei.reload.encrypted_password.to_s
  end

  test "an account moved without its password gets no code once Google or Apple is linked, or when switched off or closed" do
    [ { google_uid: "g-1" }, { apple_uid: "a-1" }, { switched_off_at: Time.current } ].each_with_index do |attributes, i|
      moved = moved_without_password(email: "moved#{i}@example.sg", **attributes)
      assert_no_emails { assert_equal ask("nobody@example.sg"), ask(moved.email) }
    end
    # A closed one is told only that it is closed (S107).
    closed = moved_without_password(email: "closed@example.sg", closed_at: Time.current)
    assert_emails(1) { assert_equal ask("nobody@example.sg"), ask(closed.email) }
    assert_equal [ [ closed.email ], "Your HiCoach account is closed" ], ActionMailer::Base.deliveries.last.then { [ _1.to, _1.subject ] }
  end

  test "a wrong code is refused and the password stays" do
    ask(DANIEL)
    finish(wrong_code)
    assert_refused "invalid_code"
    assert_equal "That code is not right or has run out. Type the one from the newest email, or ask for a new one.", response.parsed_body.dig("error", "message")
    assert signs_in?("correct-horse")
  end

  test "a code stops working after 15 minutes" do
    ask(DANIEL)
    travel(14.minutes) { assert EmailCodes.redeem(DANIEL, emailed_code, purpose: "password_reset") }

    ask(DANIEL)
    travel(15.minutes + 1.second) { finish(emailed_code) }
    assert_refused "invalid_code"
    assert signs_in?("correct-horse")
  end

  test "a code works once" do
    ask(DANIEL)
    finish(emailed_code)
    assert_response :created
    finish(emailed_code, password: "another-password")
    assert_refused "invalid_code"
    assert signs_in?("new-horse-battery")
  end

  test "only the newest code works" do
    ask(DANIEL)
    older = emailed_code
    ask(DANIEL)
    newer = emailed_code
    skip "the two codes came out the same" if older == newer

    finish(older)
    assert_refused "invalid_code"
    finish(newer)
    assert_response :created
  end

  test "five wrong tries burn the code: the right one is then refused" do
    ask(DANIEL)
    right = emailed_code
    4.times { finish(wrong_code) }
    assert EmailCode.exists?(email: DANIEL), "four wrong tries leave the code alive"
    finish(wrong_code)
    finish(right)
    assert_refused "invalid_code"
    assert signs_in?("correct-horse")
  end

  test "a new password of under 8 characters, or over 72 bytes, is refused before the code is tried, so the code still works" do
    ask(DANIEL)
    finish(emailed_code, password: "seven77")
    assert_refused "invalid_password"
    assert_equal "Use a password of 8 characters or more.", response.parsed_body.dig("error", "message")

    # 72 is counted in bytes: 25 Chinese characters are 75.
    [ "a" * 73, "球" * 25 ].each do |long|
      finish(emailed_code, password: long)
      assert_refused "invalid_password"
      assert_equal "That password is too long. Use a shorter one.", response.parsed_body.dig("error", "message")
    end

    finish(emailed_code, password: "a" * 72)
    assert_response :created
  end

  test "a password of exactly 8 characters is taken, and a shorter one set before still signs in" do
    users(:daniel).update!(password: "abc123")
    assert signs_in?("abc123")

    ask(DANIEL)
    finish(emailed_code, password: "eight888")
    assert_response :created
    assert signs_in?("eight888")
  end

  test "a list or an object where the email, the code or the password should be is refused" do
    post "/api/v1/password_resets", params: { email: [ DANIEL ] }, as: :json
    assert_response :bad_request
    assert_no_enqueued_jobs

    ask(DANIEL)
    [ { email: { a: DANIEL } }, { code: [ emailed_code ] }, { password: [ "new-horse-battery" ] } ].each do |odd|
      post "/api/v1/password_resets/finish", params: { email: DANIEL, code: emailed_code, password: "new-horse-battery" }.merge(odd), as: :json
      assert_equal [ 400, "bad_request" ], [ response.status, response.parsed_body.dig("error", "code") ]
    end
    assert signs_in?("correct-horse")
  end

  test "an account whose other details break a newer rule can still reset" do
    users(:daniel).update_column(:whatsapp_number, "not a number")
    ask(DANIEL)
    finish(emailed_code)
    assert_response :created
    assert signs_in?("new-horse-battery")
  end

  test "one email can be asked about five times a day, whether or not it has an account" do
    with_counting do
      [ DANIEL, "nobody@example.sg" ].each do |email|
        5.times { assert_equal 202, ask(email).first }
        assert_equal [ 429, "too_many_tries" ], [ ask(email).first, response.parsed_body.dig("error", "code") ]
        assert_equal "That is the most codes for one email in a day. The newest one works for 15 minutes. After that, try again tomorrow.", response.parsed_body.dig("error", "message")
      end
      assert_emails 5
    end
  end

  test "one connection can ask 200 times an hour and try 400 times an hour" do
    with_counting do
      200.times { |i| assert_equal 202, ask("person#{i}@example.sg").first }
      assert_equal 429, ask("person200@example.sg").first
      assert_equal "Too many tries from this connection. Try again in an hour.", response.parsed_body.dig("error", "message")

      400.times { finish("00000000", email: "nobody@example.sg") }
      assert_refused "invalid_code"
      finish("00000000", email: "nobody@example.sg")
      assert_response :too_many_requests
    end
  end

  test "the app and hicoach.app share one count for a connection" do
    with_counting do
      100.times { |i| post "/api/v1/password_resets", params: { email: "app#{i}@example.sg" }, as: :json }
      100.times { |i| post "/auth/forgot", params: { email: "page#{i}@example.sg" } }
      assert_redirected_to "/auth/reset?return_to=%2Fhome"

      post "/api/v1/password_resets", params: { email: "one-more@example.sg" }, as: :json
      assert_response :too_many_requests
      post "/auth/forgot", params: { email: "one-more@example.sg" }
      assert_redirected_to "/auth/forgot?return_to=%2Fhome"
    end
  end

  test "one email written in capitals or with spaces is one email, in the app and on hicoach.app together" do
    with_counting do
      [ DANIEL, " DANIEL@EXAMPLE.SG " ].each { |email| 2.times { post "/api/v1/password_resets", params: { email: email }, as: :json } }
      post "/auth/forgot", params: { email: "Daniel@Example.sg" }
      assert_redirected_to "/auth/reset?return_to=%2Fhome"

      post "/api/v1/password_resets", params: { email: "daniel@Example.SG" }, as: :json
      assert_response :too_many_requests
      post "/auth/forgot", params: { email: "  daniel@example.sg" }
      assert_redirected_to "/auth/forgot?return_to=%2Fhome"
    end
  end

  test "every address in one IPv6 /64 is one connection, and another /64 is another" do
    with_counting do
      400.times { |i| finish("00000000", email: "nobody@example.sg", from: "2001:db8:1:2::#{(i + 1).to_s(16)}") }
      assert_refused "invalid_code"
      finish("00000000", email: "nobody@example.sg", from: "2001:db8:1:2:ffff::9")
      assert_response :too_many_requests

      finish("00000000", email: "nobody@example.sg", from: "2001:db8:1:3::1")
      assert_refused "invalid_code"
      # IPv4 is counted address by address.
      finish("00000000", email: "nobody@example.sg", from: "203.0.113.7")
      assert_refused "invalid_code"
    end
  end

  test "a code whose job waited longer than a code lasts isn't sent, and one asked for afterwards is" do
    now = t("2026-12-12 08:45")
    travel_to(now) { 2.times { post "/api/v1/password_resets", params: { email: DANIEL }, as: :json } }
    first, second = enqueued_jobs.dup
    clear_enqueued_jobs
    travel_to(now + 15.minutes) { ActiveJob::Base.execute(first) }
    assert_emails 1
    travel_to(now + 15.minutes + 1.second) { ActiveJob::Base.execute(second) }
    assert_emails 1
    travel_to(now + 3.days) { ask(DANIEL) }
    assert_emails 2
  end

  test "the code is in no answer and in no log, even a log that keeps everything" do
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log, level: :debug)
    Rails.logger.broadcast_to(logger)
    ask(DANIEL)
    asked = response.body
    code = emailed_code
    finish(code)
    Rails.logger.stop_broadcasting_to(logger)

    assert_includes log.string, "Performed PasswordResetCodeJob", "the log was being read"
    # The eight digits standing alone, not eight digits inside an id or a time.
    refute_match(/(?<![\w.:-])#{code}(?![\w-])/, log.string)
    [ asked, response.body ].each { refute_includes _1, code }
  end

  test "only a digest of the code is kept, and where email is off no code is made" do
    ask(DANIEL)
    refute_includes EmailCode.sole.attributes.values.map(&:to_s).join(" "), emailed_code

    EmailCode.delete_all
    Emails.stub(:on?, false) { assert_no_emails { ask(DANIEL) } }
    assert_equal 0, EmailCode.count
  end

  test "codes that ran out are cleared once a day, and one still alive stays" do
    nightly = YAML.load_file(Rails.root.join("config/recurring.yml")).dig("production", "clear_email_codes", "command")
    ask(DANIEL)
    travel(10.minutes) { ask("nobody@example.sg") }
    travel(20.minutes) do
      eval(nightly) # what the timer runs
      assert_equal [ "nobody@example.sg" ], EmailCode.pluck(:email)
    end
  end
end
