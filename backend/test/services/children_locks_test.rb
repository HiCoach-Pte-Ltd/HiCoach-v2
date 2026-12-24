require "test_helper"
require "support/own_connections"

# Two things at once with one child (Children.remove). Each has its own database connection, as for real, so this
# runs outside a transaction and clears up after itself.
class ChildrenLocksTest < ActiveSupport::TestCase
  include OwnConnections

  self.use_transactional_tests = false

  setup do
    @parents = %w[wei.ling jun.hao].map { User.create!(email: "#{_1}@example.sg", name: _1.titleize, password: "correct-horse", roles: [ "parent" ]) }
    @child = Learner.create!(name: "Zoe", birth_year: 2019)
    @parents.each { GuardianLink.create!(parent: _1, learner: @child) }
  end

  teardown do
    finish_threads
    CoachStudent.where(learner_id: @child.id).delete_all
    GuardianLink.where(learner_id: @child.id).delete_all
    Learner.where(id: @child.id).delete_all
    @parents.each(&:delete)
  end

  def remove(parent) = Children.remove(parent, Learner.find(@child.id))

  # The first one's removal, held just before it is saved.
  def holding(go)
    held = Queue.new
    thread = on_its_own_connection do
      ActiveRecord::Base.transaction do
        yield
        held << true
        go.pop
      end
    end
    assert held.pop(timeout: 5), "the first never got that far"
    thread
  end

  def waiting_for_the_child
    ActiveRecord::Base.connection.select_value("SELECT count(*) FROM pg_locks WHERE NOT granted AND locktype IN ('transactionid', 'tuple')")
  end

  test "both parents take the child off their list at once: the second is then the only parent, and the child is deleted" do
    go = gate
    first = holding(go) { remove(@parents.first) }
    second = on_its_own_connection { remove(@parents.last) }
    wait_until("the second waits for the first") { waiting_for_the_child.positive? }
    go << true

    assert_equal [ :done, :done ], [ first, second ].map { _1.join(15)&.value }
    assert_not Learner.exists?(@child.id), "nobody can open a child with no parent left"
  end

  test "a coach's student is made of the child as an only parent removes the child: the child stays, and the reason is said" do
    GuardianLink.where(learner_id: @child.id, parent_id: @parents.last.id).delete_all
    go = gate
    booking = holding(go) { CoachStudent.create!(coach_profile: coach_profiles(:mei), payer: @parents.first, learner: @child, joined_on: Date.new(2026, 12, 12)) }
    refused = nil
    removing = on_its_own_connection { refused = (remove(@parents.first); nil) rescue refused = $! }
    wait_until("the removing waits for the booking") { waiting_for_the_child.positive? }
    go << true

    assert_equal [ :done, :done ], [ booking, removing ].map { _1.join(15)&.value }
    assert_equal "Zoe has had a lesson or class booked, so Zoe can't be removed.", refused&.message
    assert Learner.exists?(@child.id)
  end

  test "pressed twice: the second changes nothing" do
    GuardianLink.where(learner_id: @child.id, parent_id: @parents.last.id).delete_all
    read_before = Learner.find(@child.id)
    remove(@parents.first)
    assert_equal read_before, Children.remove(@parents.first, read_before)
  end
end
