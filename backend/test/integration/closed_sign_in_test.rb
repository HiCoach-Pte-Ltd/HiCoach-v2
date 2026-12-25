require "test_helper"
require "minitest/mock"

# Somebody who closed their account tries to sign in with their password (docs/decisions-to-check.md, S107). The page
# says what it says for any address; only the inbox is told that the account is closed.
class ClosedSignInTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  WRONG = "Email or password is not right.".freeze
  ALEX = "alex@example.sg".freeze

  setup do
    @alex = users(:alex)
    @alex.update_columns(email: ALEX, closed_at: 1.year.ago, encrypted_password: nil)
    @cache = ActiveSupport::Cache::MemoryStore.new
  end

  def in_the_app(email)
    post "/api/v1/sessions", params: { email: email, password: "correct-horse" }, as: :json
    [ response.status, response.parsed_body ]
  end

  def on_the_page(email)
    post "/auth/password", params: { email: email, password: "correct-horse", return_to: "/my/home" }
    [ response.status, response.location, flash[:sign_in_error] ]
  end

  def with_a_cache(&) = Rails.stub(:cache, @cache, &)
  def sent = ActionMailer::Base.deliveries.map { [ _1.to, _1.subject ] }

  test "the answer and the work are the same for a closed account, an open one and no account at all" do
    addresses = [ ALEX, users(:daniel).email, "nobody@example.sg" ]
    users(:daniel).update!(password: "another-horse")
    [ method(:in_the_app), method(:on_the_page) ].each do |way|
      seen = addresses.map do |email|
        asked = []
        counted = ->(*, payload) { asked << payload[:name] unless payload[:cached] || payload[:name] == "SCHEMA" }
        answer = ActiveSupport::Notifications.subscribed(counted, "sql.active_record") do
          assert_enqueued_jobs(1, only: ClosedSignInJob) { assert_enqueued_jobs(1) { way.call(email) } } && nil
        end
        [ answer, asked, response.status, response.body.sub(email, "") ]
      end
      assert_equal 1, seen.uniq.size, way.name
    end
    assert_equal [ 401, { "error" => { "code" => "invalid_login", "message" => WRONG } } ], in_the_app(ALEX)
    assert_equal WRONG, on_the_page(ALEX).last
  end

  test "the owner of the closed account is told by email, once a day however often it is tried" do
    with_a_cache do
      perform_enqueued_jobs { 3.times { in_the_app(" Alex@Example.SG ") } && on_the_page(ALEX) }
      assert_equal [ [ [ ALEX ], "Your HiCoach account is closed" ] ], sent
      words = ActionMailer::Base.deliveries.sole.text_part.body.to_s
      assert_includes words, "The account it belonged to is closed, so nobody can sign in to it."
      assert_includes words, "sign in with Google or Apple and this email, and you get a new account with nothing in it."
      refute_match(/http/, words)

      travel 23.hours
      perform_enqueued_jobs { in_the_app(ALEX) }
      assert_equal 1, sent.size
      travel 2.hours
      perform_enqueued_jobs { in_the_app(ALEX) }
      assert_equal 2, sent.size
    end
  end

  test "\"Forgot password?\" tells them the same, and sends no code" do
    with_a_cache { perform_enqueued_jobs { post "/api/v1/password_resets", params: { email: ALEX }, as: :json } }
    assert_response :accepted
    assert_equal [ [ [ ALEX ], "Your HiCoach account is closed" ] ], sent
  end

  test "nobody else is emailed: no account, a wrong password, an account switched off by staff" do
    users(:marcus).update_columns(switched_off_at: Time.current)
    with_a_cache do
      perform_enqueued_jobs { [ "nobody@example.sg", users(:daniel).email, users(:marcus).email, "", nil ].each { post "/api/v1/sessions", params: { email: _1, password: "nope" }, as: :json } }
    end
    assert_empty sent
  end

  test "an account started again with the same email gets no word about the closed one" do
    User.create!(@alex.attributes.slice("name").merge(email: ALEX, password: "another-horse"))
    with_a_cache { perform_enqueued_jobs { in_the_app(ALEX) } }
    assert_empty sent
  end

  test "an account staff switched off, and HiCoach closed later, gets no email: it can't start again" do
    @alex.update_columns(switched_off_at: 3.years.ago)
    with_a_cache { perform_enqueued_jobs { in_the_app(ALEX) } }
    assert_empty sent
  end

  test "a queue that is down doesn't change the answer" do
    down = ->(*) { raise ActiveRecord::ConnectionNotEstablished, "down" }
    ClosedSignInJob.stub(:perform_later, down) { assert_equal 401, in_the_app(ALEX).first }
  end
end
