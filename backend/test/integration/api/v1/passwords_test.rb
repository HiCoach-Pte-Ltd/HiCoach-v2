require "test_helper"
require "minitest/mock"

class Api::V1::PasswordsTest < ActionDispatch::IntegrationTest
  INVALID_CODE = { "error" => { "code" => "invalid_code", "message" => "That code didn't work. Ask for a new one." } }.freeze

  # Asks for a code for the email, runs the queued job and returns the code from the email sent.
  def request_code(email)
    perform_enqueued_jobs do
      post "/api/v1/passwords/code", params: { email: email }, as: :json
    end
    assert_response :accepted
    ActionMailer::Base.deliveries.last.text_part.body.to_s[/\d{6}/]
  end

  def reset(email: "daniel@example.sg", code:, password: "new-secret-1")
    post "/api/v1/passwords/reset", params: { email: email, code: code, password: password }, as: :json
  end

  def wrong(code)
    code == "000000" ? "111111" : "000000"
  end

  # Runs the block with the rate limits counting in a real (memory) store: the test
  # environment's cache is a null store, which never counts.
  def with_rate_limits(&block)
    memory = ActiveSupport::Cache::MemoryStore.new
    Api::V1::PasswordsController.cache_store.stub(:increment, ->(*args, **opts) { memory.increment(*args, **opts) }, &block)
  end

  test "a code is emailed for an account with a password; only its digest is stored" do
    assert_enqueued_with(job: PasswordResetCodeJob, args: [ "daniel@example.sg" ]) do
      post "/api/v1/passwords/code", params: { email: "daniel@example.sg" }, as: :json
    end
    assert_response :accepted
    assert_nil PasswordResetCode.find_by(user: users(:daniel)), "the request itself does no lookup"

    assert_emails(1) { perform_enqueued_jobs }
    record = PasswordResetCode.find_by!(user: users(:daniel))
    assert_equal 0, record.attempts
    assert_in_delta 15.minutes.from_now, record.expires_at, 5.seconds

    mail = ActionMailer::Base.deliveries.last
    assert_equal [ "daniel@example.sg" ], mail.to
    code = mail.text_part.body.to_s[/\d{6}/]
    assert_match(/\A\d{6}\z/, code)
    assert_not_includes record.code_digest, code
    assert record.matches?(code)
  end

  test "the queued job carries only the email, never the code" do
    post "/api/v1/passwords/code", params: { email: "daniel@example.sg" }, as: :json
    job_args = enqueued_jobs.last[:args]
    assert_equal [ "daniel@example.sg" ], job_args
    perform_enqueued_jobs
    code = ActionMailer::Base.deliveries.last.text_part.body.to_s[/\d{6}/]
    assert_not_includes job_args.to_s, code
  end

  test "every email gets the same answer and the same queued job; only a password account gets an email" do
    social = User.create!(email: "social@example.sg", name: "Social Only", google_uid: "g-9")

    post "/api/v1/passwords/code", params: { email: "daniel@example.sg" }, as: :json
    expected = [ response.status, response.parsed_body ]

    [ "nobody@example.sg", social.email ].each do |email|
      assert_enqueued_with(job: PasswordResetCodeJob, args: [ email ]) do
        post "/api/v1/passwords/code", params: { email: email }, as: :json
      end
      assert_equal expected, [ response.status, response.parsed_body ], email
    end

    assert_emails(1) { perform_enqueued_jobs }
    assert_equal [ "daniel@example.sg" ], ActionMailer::Base.deliveries.last.to
    assert_nil PasswordResetCode.find_by(user: social)
  end

  test "a missing email is a bad request" do
    post "/api/v1/passwords/code", params: {}, as: :json
    assert_response :bad_request
    assert_equal "bad_request", response.parsed_body.dig("error", "code")
  end

  test "a new request a minute later replaces the earlier code" do
    first = request_code("daniel@example.sg")
    travel 61.seconds
    second = request_code("daniel@example.sg")
    while second == first
      travel 61.seconds
      second = request_code("daniel@example.sg")
    end

    assert_equal 1, PasswordResetCode.where(user: users(:daniel)).count
    reset(code: first)
    assert_equal INVALID_CODE, response.parsed_body
    reset(code: second)
    assert_response :created
  end

  test "the 60 seconds count from the latest code, a replaced one included" do
    request_code("daniel@example.sg")
    travel 61.seconds
    second = request_code("daniel@example.sg")
    replaced = PasswordResetCode.find_by!(user: users(:daniel))
    assert_in_delta Time.current, replaced.created_at, 1.second

    travel 30.seconds
    assert_no_emails do
      perform_enqueued_jobs { post "/api/v1/passwords/code", params: { email: "daniel@example.sg" }, as: :json }
    end
    assert_response :accepted
    assert_equal replaced.code_digest, replaced.reload.code_digest

    reset(code: second)
    assert_response :created
  end

  test "a request within 60 seconds of the last code does nothing, with the same answer" do
    code = request_code("daniel@example.sg")
    expected = [ response.status, response.parsed_body ]
    record = PasswordResetCode.find_by!(user: users(:daniel))

    travel 59.seconds
    assert_no_emails do
      perform_enqueued_jobs { post "/api/v1/passwords/code", params: { email: "daniel@example.sg" }, as: :json }
    end
    assert_equal expected, [ response.status, response.parsed_body ]
    assert_equal record.code_digest, record.reload.code_digest

    reset(code: code)
    assert_response :created
  end

  test "five code requests per email in 15 minutes; the sixth is refused" do
    with_rate_limits do
      5.times do
        post "/api/v1/passwords/code", params: { email: "daniel@example.sg" }, as: :json
        assert_response :accepted
      end
      post "/api/v1/passwords/code", params: { email: " Daniel@Example.SG" }, as: :json
      assert_response :too_many_requests
      assert_equal "too_many_requests", response.parsed_body.dig("error", "code")
      assert_equal "Too many tries. Try again in 15 minutes.", response.parsed_body.dig("error", "message")

      post "/api/v1/passwords/code", params: { email: "lisa.moh@example.sg" }, as: :json
      assert_response :accepted, "another email has its own count"
      reset(code: "123456")
      assert_response :unprocessable_content, "the reset has its own count"
    end
  end

  test "five resets per email in 15 minutes; the sixth is refused even with the right code" do
    code = request_code("daniel@example.sg")
    with_rate_limits do
      5.times do
        reset(code: "000000", password: "short")
        assert_response :unprocessable_content
      end
      reset(email: "DANIEL@example.sg", code: code)
      assert_response :too_many_requests
      assert_equal "too_many_requests", response.parsed_body.dig("error", "code")
    end
  end

  test "the right code sets the password, signs in like a normal sign-in and signs out every old token" do
    old_token = sign_in(:daniel)
    code = request_code("daniel@example.sg")

    reset(code: code, password: "new-secret-1")
    assert_response :created
    assert_equal %w[token user], response.parsed_body.keys.sort
    assert_equal({ "id" => users(:daniel).id, "name" => "Daniel Reyes", "roles" => [ "coach" ] }, response.parsed_body["user"])
    new_token = response.parsed_body["token"]

    get "/api/v1/me", headers: bearer(old_token)
    assert_response :unauthorized
    get "/api/v1/me", headers: bearer(new_token)
    assert_response :success

    assert_nil PasswordResetCode.find_by(user: users(:daniel))
    post "/api/v1/sessions", params: { email: "daniel@example.sg", password: "correct-horse" }, as: :json
    assert_response :unauthorized
    post "/api/v1/sessions", params: { email: "daniel@example.sg", password: "new-secret-1" }, as: :json
    assert_response :created
  end

  test "a code cannot be used twice" do
    code = request_code("daniel@example.sg")
    reset(code: code)
    assert_response :created
    reset(code: code, password: "another-secret")
    assert_response :unprocessable_content
    assert_equal INVALID_CODE, response.parsed_body
  end

  test "wrong codes count; after five the code is dead even with the right code" do
    code = request_code("daniel@example.sg")
    5.times do |i|
      reset(code: wrong(code))
      assert_response :unprocessable_content
      assert_equal INVALID_CODE, response.parsed_body
      assert_equal i + 1, PasswordResetCode.find_by!(user: users(:daniel)).attempts
    end

    reset(code: code)
    assert_response :unprocessable_content
    assert_equal INVALID_CODE, response.parsed_body
    assert Identity::PasswordLogin.call(email: "daniel@example.sg", password: "correct-horse")
  end

  test "four wrong codes still leave the right code working" do
    code = request_code("daniel@example.sg")
    4.times { reset(code: wrong(code)) }
    reset(code: code)
    assert_response :created
  end

  test "an expired code fails" do
    code = request_code("daniel@example.sg")
    travel 15.minutes + 1.second do
      reset(code: code)
    end
    assert_response :unprocessable_content
    assert_equal INVALID_CODE, response.parsed_body
  end

  test "no account, no code, and an account without a password all give the same answer" do
    social = User.create!(email: "social@example.sg", name: "Social Only", apple_uid: "a-9")
    reset(email: "nobody@example.sg", code: "123456")
    assert_equal INVALID_CODE, response.parsed_body
    reset(email: "daniel@example.sg", code: "123456")
    assert_equal INVALID_CODE, response.parsed_body
    reset(email: social.email, code: "123456")
    assert_equal INVALID_CODE, response.parsed_body
    assert_response :unprocessable_content
  end

  test "email is matched ignoring case and spaces, both when asking and when resetting" do
    code = request_code("  Daniel@Example.SG ")
    assert_equal [ "daniel@example.sg" ], ActionMailer::Base.deliveries.last.to
    reset(email: "DANIEL@example.sg ", code: code)
    assert_response :created
  end

  test "a password outside the rules is refused and the code still works" do
    code = request_code("daniel@example.sg")
    [ "", "short", "x" * 129 ].each do |password|
      reset(code: code, password: password)
      assert_response :unprocessable_content
      assert_equal "invalid_password", response.parsed_body.dig("error", "code"), password.inspect
      assert_equal "Use a password of 6 to 128 characters.", response.parsed_body.dig("error", "message")
    end
    assert_equal 0, PasswordResetCode.find_by!(user: users(:daniel)).attempts
    reset(code: code, password: "x" * 128)
    assert_response :created
  end
end
