require "test_helper"
require "minitest/mock"
require "support/own_connections"

# A parent takes an account over (Q87) in the moment staff move a student's old account to it or from it (P49), or change
# its email (P54). Each has its own database connection, as for real, so this runs outside a transaction and clears up
# after itself.
class LandingTogetherLocksTest < ActiveSupport::TestCase
  include OwnConnections

  self.use_transactional_tests = false

  MAY = "may.join@example.sg".freeze

  setup do
    @old = User.create!(email: "tom.old@example.sg", name: "Tom", password: "correct-horse", roles: %w[student], parent_needed: true)
    @new = User.create!(email: "tom.new@example.sg", name: "Tom", google_uid: "g-tom-new", roles: %w[student], parent_needed: true)
    @sam = User.create!(email: "sam.join@hicoach.app", name: "Sam", roles: %w[admin])
    StaffMember.create!(email: @sam.email, user: @sam, approves_payouts: true)
    @join = AccountJoin.create!(first: @old, second: @new, started_by: @sam, created_at: Time.current, code_ok_at: Time.current)
    EmailCodes.send(:keep, Identity::ParentTakesOver::PURPOSE, MAY, "22222222", Time.current)
  end

  teardown do
    finish_threads
    everyone = [ @old, @new, @sam ].map(&:id)
    AccountJoin.where(id: @join.id).delete_all
    EmailChange.where(user_id: everyone).delete_all
    EmailCode.where(email: MAY).delete_all
    SecurityEvent.where(user_id: everyone).delete_all
    StaffMember.where(user_id: everyone).delete_all
    User.where(id: everyone).delete_all
  end

  def take_over(user)
    Identity::ParentTakesOver.call(User.find(user.id), email: MAY, code: "22222222", name: "May Lock", adult: true, password: "tennis-on-sunday", place: "web")
  end

  def move = Admin::OldAccounts.move!(AccountJoin.find(@join.id), by: @sam, now: Time.current)
  def waiting = ActiveRecord::Base.connection.select_value("SELECT count(*) FROM pg_locks WHERE NOT granted AND locktype IN ('transactionid', 'tuple')")

  # The first is held inside its transaction, with the accounts locked, until the second waits for it. What the second said.
  def at_once(held_at, first, second)
    inside = Queue.new
    go = gate
    owner, name = held_at
    real = owner.method(name)
    said = nil
    owner.stub(name, ->(*args, **rest) { inside << true; go.pop; real.call(*args, **rest) }) do
      one = on_its_own_connection(&first)
      assert inside.pop(timeout: 5), "the first never got there"
      two = on_its_own_connection { said = second.call rescue said = $! }
      wait_until("the second waits for the first") { waiting.positive? }
      go << true
      assert_equal [ :done, :done ], [ one, two ].map { _1.join(15)&.value }
    end
    said
  end

  %i[old new].each do |which|
    test "the parent takes the #{which} account over first: staff's move is refused, and nothing moved" do
      user = instance_variable_get("@#{which}")
      refused = at_once([ AccountJoin, :email_changed ], -> { take_over(user) }, -> { move })
      assert_kind_of Admin::Refused, refused
      assert_equal [ MAY, nil, nil ], [ user.reload.email, @new.reload.closed_at, @join.reload.moved_at ]
    end
  end

  %i[old new].each do |which|
    test "staff move first, and the parent takes the #{which} account over in that moment: refused, and the move stands" do
      user = instance_variable_get("@#{which}")
      refused = at_once([ Admin::OldAccounts, :take_over ], -> { move }, -> { take_over(user) })
      assert_kind_of Identity::Access::Refused, refused
      assert_equal [ "tom.new@example.sg", "tom.old@example.sg", true, true ], [ @old.reload.email, @new.reload.email, @new.closed_at.present?, user.reload.parent_needed ]
    end
  end

  # P54 with Q87
  test "staff change the email first, and the parent takes the account over in that moment: refused, and staff's email stays" do
    change = -> { Admin::EmailChanges.change(User.find(@old.id), to: "tom.third@example.sg", reason: "Called back", by: @sam, now: Time.current) }
    refused = at_once([ AccountJoin, :email_changed ], change, -> { take_over(@old) })
    assert_kind_of Identity::Access::Refused, refused
    assert_equal [ "tom.third@example.sg", true ], @old.reload.slice(:email, :parent_needed).values
  end
end
