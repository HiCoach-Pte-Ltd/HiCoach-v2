require "test_helper"
require "minitest/mock"

# How often a password can be tried (PasswordTryLimits; spec, "Limits on passwords, messages and
# uploads"), in the app and on hicoach.app: 10 tries in 15 minutes for one email from one connection,
# and 1,000 an hour from one connection, right or wrong. The app and the pages share one count.
class PasswordTriesTest < ActionDispatch::IntegrationTest
  DANIEL = "daniel@example.sg".freeze
  HOME = "203.0.113.7".freeze
  FOR_EMAIL = "Too many tries with this email. Try again in 15 minutes.".freeze
  FROM_HERE = "Too many tries from this connection. Try again in an hour.".freeze

  setup { travel_to t("2026-12-12 08:45") }

  # Request limits count in the cache, and tests run with none: this gives each test a real one.
  def with_counting(&)
    store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }, &)
  end

  def app_try(password = "nope", email: DANIEL, from: HOME)
    post "/api/v1/sessions", params: { email: email, password: password }, as: :json, env: { "REMOTE_ADDR" => from }
    response.status
  end

  def web_try(password = "nope", email: DANIEL, from: HOME)
    post "/auth/password", params: { email: email, password: password, return_to: "/account" }, env: { "REMOTE_ADDR" => from }
    assert_redirected_to "/account"
    flash[:sign_in_error]
  end

  def google_try(password, email: DANIEL)
    Identity::GoogleToken.stub(:verify, { uid: "g-1", email: email, name: "Daniel", hd: nil }) do
      post "/api/v1/sessions/google", params: { id_token: "x", password: password }.compact, as: :json, env: { "REMOTE_ADDR" => HOME }
    end
    response.status
  end

  def web_google_try(password)
    Identity::GoogleToken.stub(:verify, { uid: "g-1", email: DANIEL, name: "Daniel", hd: nil }) do
      post "/auth/google", params: { credential: "x", password: password }.compact, as: :json, env: { "REMOTE_ADDR" => HOME }
    end
    [ response.status, response.parsed_body["error"] ]
  end

  def said = response.parsed_body.fetch("error").values_at("code", "message")

  test "after 10 tries for one email even the right password waits, in the app and on hicoach.app" do
    with_counting do
      9.times { assert_equal 401, app_try }
      assert_equal "Email or password is not right.", web_try(email: "  Daniel@Example.SG ")
      assert_equal 429, app_try("correct-horse")
      assert_equal [ "too_many_tries", FOR_EMAIL ], said
      assert_equal FOR_EMAIL, web_try("correct-horse")
      assert_equal DANIEL, flash[:sign_in_email]
      get "/account"
      assert_select "p#sign-in-error", FOR_EMAIL

      # Another email, and Daniel somewhere else, are not held up.
      assert_equal 201, app_try("correct-horse", email: users(:lisa).email)
      assert_equal 201, app_try("correct-horse", from: "198.51.100.4")
    end
  end

  # One line can be handed a whole /48: each /64 in it isn't a new start for the same email.
  test "over IPv6 the tries for one email count a whole /48 together, and nobody else there is held up" do
    with_counting do
      10.times { |i| assert_equal 401, app_try(from: "2001:db8:1:#{i}::1") }
      assert_equal 429, app_try("correct-horse", from: "2001:db8:1:ffff::1")
      assert_equal FOR_EMAIL, said.last
      assert_equal 201, app_try("correct-horse", email: users(:lisa).email, from: "2001:db8:1:ffff::1")
      assert_equal 201, app_try("correct-horse", from: "2001:db8:2:1::1")
    end
  end

  test "an email with no account is slowed down the same way" do
    with_counting do
      answers = [ DANIEL, "nobody@example.sg" ].map do |email|
        Array.new(11) { [ app_try(email: email), said ] }
      end
      assert_equal answers.first, answers.last
      assert_equal 429, answers.last.last.first
    end
  end

  test "the password asked for when linking Google counts with the others" do
    with_counting do
      10.times { assert_equal 401, google_try("nope") }
      assert_equal 429, google_try("correct-horse")
      assert_equal "too_many_tries", said.first
      assert_equal 429, app_try("correct-horse")
      assert_nil users(:daniel).reload.google_uid
      # A Google sign-in without a password tries none.
      assert_equal 409, google_try(nil)
    end
  end

  test "the password hicoach.app asks for when linking Google counts with the others too" do
    with_counting do
      10.times { assert_equal [ 422, "Email or password is not right." ], web_google_try("nope") }
      assert_equal [ 429, FOR_EMAIL ], web_google_try("correct-horse")
      assert_equal 429, app_try("correct-horse")
      assert_nil users(:daniel).reload.google_uid
      assert_equal 422, web_google_try(nil).first
    end
  end

  test "a Google sign-in that can't be read is refused before its password is counted" do
    Identity::GoogleToken.stub(:verify, ->(*) { raise Identity::InvalidToken }) do
      post "/auth/google", params: { credential: "x", password: "nope" }, as: :json
    end
    assert_equal [ 422, "That sign-in didn't work. Try again." ], [ response.status, response.parsed_body["error"] ]
  end

  test "one connection gets 1,000 tries an hour, whichever emails it tries; an IPv6 home is one connection" do
    with_counting do
      try = ->(i) { assert_equal 401, app_try(email: "person#{i}@example.sg", from: "2001:db8:1:2::#{(i + 1).to_s(16)}") }
      # Staff hear of it once, past 500, and nobody trying to sign in notices.
      assert_empty capture_error_reports { 500.times(&try) }
      told = capture_error_reports { (500...1_000).each(&try) }
      assert_equal [ "Many password tries from one connection" ], told.map { _1.error.message }
      assert_match(/More than 500 passwords.*Do nothing the first time/, told.first.context[:what_it_means])
      assert_no_match(/2001:|person|@/, told.first.context.to_s + told.first.error.message)
      travel 1.minute
      assert_equal 429, app_try(email: DANIEL, from: "2001:db8:1:2:ffff::9")
      assert_equal [ "too_many_tries", FROM_HERE ], said
      assert_equal FROM_HERE, web_try(from: "2001:db8:1:2::5")
      assert_equal 401, app_try(from: "2001:db8:1:3::1")
    end
  end

  test "a hundred people behind one address can sign in on hicoach.app in the same minute" do
    with_counting do
      100.times { |i| assert_equal "Email or password is not right.", web_try(email: "person#{i}@example.sg") }
    end
  end

  test "on hicoach.app the current password is slowed down too, said under its own field, and the right one waits" do
    web_try("correct-horse")
    with_counting do
      change = ->(current) { post "/account/password", params: { current_password: current, password: "new-horse-battery" }, env: { "REMOTE_ADDR" => HOME } }
      10.times { change.("nope") }
      assert_no_changes(-> { User.find_by!(email: DANIEL).encrypted_password }) { change.("correct-horse") }
      assert_redirected_to "/account/password"
      follow_redirect!
      assert_select "#current_password-error", FOR_EMAIL
      assert_select "#current_password[aria-invalid=true]"
    end
  end
end
