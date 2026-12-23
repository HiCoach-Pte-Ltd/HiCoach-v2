require "test_helper"
require "support/own_connections"

# Two people who approve payouts taking it from each other at the same moment (spec, "Naming them": there is
# always at least one). Each has its own database connection, as for real, so this test runs outside a
# transaction and clears up after itself.
module Admin
  class StaffListLocksTest < ActiveSupport::TestCase
    include OwnConnections

    self.use_transactional_tests = false

    setup do
      @people = %w[ann ben].map do |name|
        user = User.create!(email: "#{name}@hicoach.app", name: name.capitalize, password: "correct-horse", roles: [ "admin" ])
        StaffMember.create!(email: user.email, user: user, approves_payouts: true)
      end
    end

    teardown do
      finish_threads
      StaffAction.where(staff_id: @people.map(&:user_id)).delete_all
      StaffMember.where(email: "cat@hicoach.app").delete_all
      StaffMember.where(id: @people.map(&:id)).delete_all
      User.where(id: @people.map(&:user_id)).delete_all
    end

    def waiting_for_a_row
      ActiveRecord::Base.connection.select_value(
        "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'"
      )
    end

    # Both have pressed: neither goes on until both wait for the row this test holds.
    def at_once(&action)
      ann, ben = @people
      results = Queue.new
      go = gate
      held = Queue.new
      on_its_own_connection do
        StaffMember.transaction do
          StaffMember.where(id: @people.map(&:id)).order(:id).lock.load
          held << true
          go.pop
        end
      end
      assert held.pop(timeout: 5)
      threads = [ [ ann, ben ], [ ben, ann ] ].map do |by, other|
        on_its_own_connection do
          action.call(StaffList.new(by: by.user), StaffMember.find(other.id))
          results << :done
        rescue StaffList::Refused => e
          results << e.message
        end
      end
      wait_until("both wait for the row") { waiting_for_a_row == 2 }
      go << true
      threads.each { assert_equal :done, _1.value }
      Array.new(2) { results.pop }
    end

    test "taking it from each other leaves one" do
      results = at_once { |list, other| list.approves_payouts!(other, false) }
      assert_equal [ "Only someone who approves payouts can change who does.", :done ], results.sort_by(&:to_s)
      assert_equal 1, StaffMember.where(id: @people.map(&:id), approves_payouts: true).count
      assert_equal 1, StaffAction.where(staff_id: @people.map(&:user_id)).count, "only the one that was done is kept"
    end

    test "adding someone twice at once adds them once and says so to the second" do
      go = gate
      held = Queue.new
      first = on_its_own_connection do
        StaffMember.transaction do
          StaffList.new(by: @people.first.user).add!("cat@hicoach.app")
          held << true
          go.pop
        end
      end
      assert held.pop(timeout: 5)
      said = nil
      second = on_its_own_connection do
        StaffList.new(by: @people.last.user).add!("cat@hicoach.app")
      rescue StaffList::Refused => e
        said = e.message
      end
      wait_until("the second waits for the first") { waiting_for_a_row == 1 }
      go << true
      assert_equal [ :done, :done ], [ first.value, second.value ]
      assert_equal "cat@hicoach.app is already on the staff list.", said
      assert_equal 1, StaffMember.where(email: "cat@hicoach.app").count
    end
  end
end
