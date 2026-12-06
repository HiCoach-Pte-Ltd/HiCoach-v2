require "test_helper"

class Identity::PasswordResetTest < ActiveSupport::TestCase
  # The SQL statements the block runs that lock a password_reset_codes row.
  def locking_queries
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].match?(/password_reset_codes.*FOR UPDATE/m) }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }
    queries
  end

  def attempt(email)
    locking_queries do
      assert_raises(Identity::PasswordReset::InvalidCode) do
        Identity::PasswordReset.reset(email: email, code: "123456", password: "new-secret-1")
      end
    end
  end

  test "an unknown email or a passwordless account runs the same locked lookup as a known one" do
    social = User.create!(email: "social@example.sg", name: "Social Only", google_uid: "g-1")
    known = attempt("daniel@example.sg")
    assert_equal 1, known.size
    assert_equal 1, attempt("nobody@example.sg").size
    assert_equal 1, attempt(social.email).size
  end

  test "issue_code does nothing for an unknown email or an account without a password" do
    User.create!(email: "social@example.sg", name: "Social Only", apple_uid: "a-1")
    assert_no_difference("PasswordResetCode.count") do
      Identity::PasswordReset.issue_code("nobody@example.sg")
      Identity::PasswordReset.issue_code("social@example.sg")
    end
    assert_empty ActionMailer::Base.deliveries
  end
end
