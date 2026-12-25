require "test_helper"
require "support/own_connections"

# A parent takes the login over in the moment the student sets a new password with a "Forgot password?" code
# (Identity::ParentTakesOver, Identity::PasswordReset). Each has its own database connection, as for real, so this runs
# outside a transaction and clears up after itself.
class Identity::ParentTakesOverLocksTest < ActiveSupport::TestCase
  include OwnConnections

  self.use_transactional_tests = false

  OLD = "tom.lock@example.sg".freeze
  MAY = "may.lock@example.sg".freeze

  setup do
    @user = User.create!(email: OLD, name: "Tom Lock", password: "correct-horse", roles: [ "student" ], parent_needed: true)
    keep(OLD, "11111111", Identity::PasswordReset::PURPOSE)
    keep(MAY, "22222222", Identity::ParentTakesOver::PURPOSE)
  end

  teardown do
    finish_threads
    EmailCode.where(email: [ OLD, MAY ]).delete_all
    SecurityEvent.where(user_id: @user.id).delete_all
    @user.reload.delete
  end

  def keep(email, code, purpose) = EmailCodes.send(:keep, purpose, email, code, Time.current)

  def take_over
    Identity::ParentTakesOver.call(User.find(@user.id), email: MAY, code: "22222222", name: "May Lock", adult: true,
                                                        password: "tennis-on-sunday", place: SecurityEvent::PLACES.first)
  end

  def reset
    Identity::PasswordReset.finish(email: OLD, code: "11111111", password: "tom-is-back-in", place: SecurityEvent::PLACES.first)
  end

  def waiting = ActiveRecord::Base.connection.select_value("SELECT count(*) FROM pg_locks WHERE NOT granted AND locktype IN ('transactionid', 'tuple')")

  test "the student's code is typed first: the parent waits for it, and the login is the parent's, with the parent's password" do
    code_used = Queue.new
    go = gate
    find = Identity::Access.method(:by_email)
    # Held between the code and the login.
    slow = ->(email) { email == OLD && (code_used << true) && go.pop; find.call(email) }
    Identity::Access.stub(:by_email, slow) do
      student = on_its_own_connection { reset }
      assert code_used.pop(timeout: 5), "the code was never used"
      parent = on_its_own_connection { take_over }
      wait_until("the parent waits for the student") { waiting.positive? }
      go << true
      assert_equal [ :done, :done ], [ student, parent ].map { _1.join(15)&.value }
    end

    @user.reload
    assert_equal [ MAY, false, true, false ],
                 [ @user.email, @user.parent_needed, @user.valid_password?("tennis-on-sunday"), @user.valid_password?("tom-is-back-in") ]
  end

  test "the parent is first: the student's code is gone" do
    take_over
    assert_equal "invalid_code", assert_raises(Identity::PasswordReset::Refused) { reset }.code
    assert @user.reload.valid_password?("tennis-on-sunday")
  end
end
