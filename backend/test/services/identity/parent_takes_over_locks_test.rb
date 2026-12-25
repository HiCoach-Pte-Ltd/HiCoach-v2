require "test_helper"
require "support/own_connections"

# A parent takes the login over in the moment the student sets a new password with a "Forgot password?" code
# (Identity::ParentTakesOver, Identity::PasswordReset), or finishes a Google or Apple sign-in with one (SignInCode). Each has its own database connection, as for real, so this runs
# outside a transaction and clears up after itself.
class Identity::ParentTakesOverLocksTest < ActiveSupport::TestCase
  include OwnConnections

  self.use_transactional_tests = false

  OLD = "tom.lock@example.sg".freeze
  MAY = "may.lock@example.sg".freeze

  setup do
    @user = User.create!(email: OLD, name: "Tom Lock", password: "correct-horse", roles: [ "student" ], parent_needed: true,
                         v1_google_uid: "google-tom-lock", v1_apple_uid: "apple-tom-lock")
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

  # A sign-in that waits for its emailed code.
  def sign_in_with(provider)
    keep(OLD, "33333333", "sign_in_#{provider}")
    Identity::SignInCode::Pending.new(provider, "#{provider}-tom-lock", User.find(@user.id))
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

  Identity::SignInCode::PROVIDERS.each do |provider, called|
    test "the student finishes a sign-in with #{called} first: the parent waits for it, and #{called} opens nothing afterwards" do
      pending = sign_in_with(provider)
      locked = Queue.new
      go = gate
      redeem = EmailCodes.method(:redeem)
      # Held between the login and the code.
      slow = ->(email, code, purpose:) { purpose == pending.purpose && (locked << true) && go.pop; redeem.call(email, code, purpose: purpose) }
      EmailCodes.stub(:redeem, slow) do
        student = on_its_own_connection { Identity::SignInCode.finish(pending, code: "33333333") }
        assert locked.pop(timeout: 5), "the login was never locked"
        parent = on_its_own_connection { take_over }
        wait_until("the parent waits for the student") { waiting.positive? }
        go << true
        assert_equal [ :done, :done ], [ student, parent ].map { _1.join(15)&.value }
      end

      assert_equal [ MAY, false, nil, nil ], @user.reload.slice(:email, :parent_needed, pending.uid_column, "v1_#{provider}_uid").values
    end

    test "the parent is first: a code for a sign-in with #{called} opens nothing" do
      pending = sign_in_with(provider)
      take_over
      assert_equal "sign_in_again", assert_raises(Identity::SignInCode::Refused) { Identity::SignInCode.finish(pending, code: "33333333") }.code
      assert_nil @user.reload[pending.uid_column]
    end
  end

  { "closed" => [ Identity::Access::CLOSED, ->(user) { Identity::Access.shut!(user, :closed_at, now: Time.current) } ],
    "switched off" => [ Identity::Access::SWITCHED_OFF, ->(user) { Identity::Access.shut!(user, :switched_off_at, now: Time.current) } ],
    "signed out everywhere" => [ Identity::ParentTakesOver::SIGNED_OUT, ->(user) { Identity::Access.sign_out_everywhere!(user, now: Time.current) } ]
  }.each do |how, (said, change)|
    test "the account is #{how} in that moment: it stays as it was, and the parent is told" do
      done = Queue.new
      go = gate
      other = on_its_own_connection do
        user = User.find(@user.id)
        user.with_lock("FOR NO KEY UPDATE") do
          change.call(user)
          done << true
          go.pop
        end
      end
      assert done.pop(timeout: 5), "the account was never #{how}"
      refused = nil
      parent = on_its_own_connection { refused = (take_over; nil) rescue refused = $! }
      wait_until("the parent waits") { waiting.positive? }
      go << true
      assert_equal [ :done, :done ], [ other, parent ].map { _1.join(15)&.value }

      assert_equal [ Identity::Access::Refused, said ], [ refused.class, refused&.message ]
      assert_equal [ OLD, "Tom Lock", true, [ "student" ] ], @user.reload.slice(:email, :name, :parent_needed, :roles).values
      assert_not SecurityEvent.exists?(user_id: @user.id, way: "parent")
    end
  end

  test "the parent presses twice: the second finds the code used, and the login is taken over once" do
    code_used = Queue.new
    go = gate
    redeem = EmailCodes.method(:redeem)
    # The first is held with its code used and nothing saved yet.
    slow = ->(email, code, purpose:) { redeem.call(email, code, purpose: purpose).tap { |right| right && (code_used << true) && go.pop } }
    EmailCodes.stub(:redeem, slow) do
      first = on_its_own_connection { take_over }
      assert code_used.pop(timeout: 5), "the code was never used"
      assert_equal "invalid_code", assert_raises(Requests::Refused) { take_over }.code
      go << true
      assert_equal :done, first.join(15)&.value
    end

    assert_equal [ MAY, false ], @user.reload.slice(:email, :parent_needed).values
    assert_equal 1, SecurityEvent.where(user_id: @user.id, way: "parent").count
  end

  test "the parent is first: the student's code is gone" do
    take_over
    assert_equal "invalid_code", assert_raises(Identity::PasswordReset::Refused) { reset }.code
    assert @user.reload.valid_password?("tennis-on-sunday")
  end
end
