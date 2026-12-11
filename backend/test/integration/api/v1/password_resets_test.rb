require "test_helper"
require "minitest/mock"

# Forgotten password in the app (spec, "Forgotten password"): a code by email, then the code with a
# new password.
class Api::V1::PasswordResetsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  DANIEL = "daniel@example.sg".freeze

  setup { ActionMailer::Base.deliveries.clear }

  # Asks for a code and does the queued work. Returns the status and the answer.
  def ask(email)
    perform_enqueued_jobs { post "/api/v1/password_resets", params: { email: email }, as: :json }
    [ response.status, response.parsed_body ]
  end

  # The six digits in the newest email, which must be to this address.
  def emailed_code(to: DANIEL)
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ to ], mail.to
    mail.text_part.body.to_s[/^\d{6}$/]
  end

  def finish(code, password: "new-horse-battery", email: DANIEL)
    post "/api/v1/password_resets/finish", params: { email: email, code: code, password: password }, as: :json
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

  test "the right code sets the password, signs the person in and ends every session they had" do
    old_token = sign_in(:daniel)
    assert_equal [ 202, { "code_lasts_minutes" => 15, "password_min_length" => 6 } ], ask("  Daniel@Example.SG ")
    assert_emails 1

    finish(emailed_code)
    assert_response :created
    assert_equal users(:daniel).id, response.parsed_body.dig("user", "id")
    get "/api/v1/me", headers: bearer(response.parsed_body.fetch("token"))
    assert_response :ok

    get "/api/v1/me", headers: bearer(old_token)
    assert_response :unauthorized
    refute signs_in?("correct-horse")
    assert signs_in?("new-horse-battery")
  end

  test "the email holds the code, how long it lasts and what to do if it wasn't asked for, and no link" do
    ask(DANIEL)
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ "Your code to set a new HiCoach password", "HiCoach <no-reply@hicoach.app>" ], [ mail.subject, mail[:from].value ]
    [ mail.text_part, mail.html_part ].each do |part|
      text = part.body.to_s
      assert_includes text, "Hi Daniel,"
      assert_includes text, emailed_code
      assert_includes text, "It lasts 15 minutes and works once."
      assert_includes text, "If you didn't ask for this, ignore this email."
      refute_match(%r{https?://|href}, text)
    end
  end

  # The answer to a try, and the database work it took (the SQL, without its values).
  def try_code(email)
    sql = []
    note = ->(*, payload) { sql << payload[:sql] }
    ActiveSupport::Notifications.subscribed(note, "sql.active_record") { finish("000000", email: email) }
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

  test "a wrong code is refused and the password stays" do
    ask(DANIEL)
    wrong = emailed_code == "111111" ? "222222" : "111111"
    finish(wrong)
    assert_refused "invalid_code"
    assert_equal "That code is not right or has run out. Ask for a new one.", response.parsed_body.dig("error", "message")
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
    wrong = right == "111111" ? "222222" : "111111"
    4.times { finish(wrong) }
    assert EmailCode.exists?(email: DANIEL), "four wrong tries leave the code alive"
    finish(wrong)
    finish(right)
    assert_refused "invalid_code"
    assert signs_in?("correct-horse")
  end

  test "a password that is too short is refused before the code is tried, so the code still works" do
    ask(DANIEL)
    finish(emailed_code, password: "short")
    assert_refused "invalid_password"
    assert_equal "Use a password of 6 to 128 characters.", response.parsed_body.dig("error", "message")
    finish(emailed_code)
    assert_response :created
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
        assert_equal "That is the most codes for one email in a day. Try again tomorrow.", response.parsed_body.dig("error", "message")
      end
      assert_emails 5
    end
  end

  test "one connection can ask 20 times an hour and try 30 times an hour" do
    with_counting do
      20.times { |i| assert_equal 202, ask("person#{i}@example.sg").first }
      assert_equal 429, ask("person20@example.sg").first
      assert_equal "Too many tries from this connection. Try again in an hour.", response.parsed_body.dig("error", "message")

      30.times { finish("000000", email: "nobody@example.sg") }
      assert_refused "invalid_code"
      finish("000000", email: "nobody@example.sg")
      assert_response :too_many_requests
    end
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
    # The six digits standing alone, not six digits inside an id or a time.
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
end
