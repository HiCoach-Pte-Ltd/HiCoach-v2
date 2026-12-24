require "test_helper"
require "support/own_connections"

# A student closes their account in the same second as a coach answers their request (spec, "A student or parent
# who leaves", point 17). Each has its own database connection, as for real, so this runs outside a transaction and
# clears up after itself.
class CloseAccountLocksTest < ActiveSupport::TestCase
  include OwnConnections

  self.use_transactional_tests = false

  def now = t("2026-12-12 08:45")
  def mei = coach_profiles(:mei)

  setup do
    @user = User.create!(email: "wei.ling@example.sg", name: "Wei Ling", password: "correct-horse", roles: [ "student" ])
    @learner = Learner.create!(name: "Wei Ling", user: @user)
    @lesson = Lesson.create!(coach_profile: mei, sport: sports(:tennis), learner: @learner, payer: @user, starts_at: t("2026-12-20 10:00"),
                             ends_at: t("2026-12-20 11:00"), status: "waiting_for_coach", created_via: "student_booking", rate_cents: 8000,
                             cancellation_window_hours: 24)
  end

  teardown do
    finish_threads
    [ Notification, LessonEvent, Cancellation ].each { _1.where(lesson_id: @lesson.id).delete_all }
    @lesson.delete
    [ GuardianLink, ParentInvite ].each { _1.where(learner_id: @child.id).delete_all } if @child
    @child&.delete
    Notification.where(user_id: [ @user, @other ].compact.map(&:id)).delete_all
    @other&.delete
    CoachStudent.where(payer_id: @user.id).delete_all
    @learner.delete
    @user.delete
  end

  def close = Identity::CloseAccount.new(User.find(@user.id), now: now).close!("CLOSE")
  def accept = Requests::AcceptBooking.new(CoachProfile.find(mei.id), Lesson.find(@lesson.id), now: now).call

  test "a closing waits for the coach's Accept, and then can't close: the lesson stays confirmed" do
    accepted = Queue.new
    go = gate
    coach = on_its_own_connection do
      CoachLock.with(mei) do
        accept
        accepted << true
        go.pop
      end
    end
    assert accepted.pop(timeout: 5), "the Accept never got Mei's lock"
    refused = nil
    closing = on_its_own_connection { refused = assert_raises(Requests::Refused) { close } }
    wait_until("the closing waits for Mei's lock") { waiting_for_a_coach == 1 }
    go << true

    assert [ coach, closing ].all? { _1.join(15) }, "something is still waiting for a lock"
    assert_equal "close_outstanding", refused.code
    assert_nil @user.reload.closed_at
    assert_equal "confirmed", @lesson.reload.status
  end

  test "an Accept that comes after the closing is refused, and the request is closed free" do
    close
    refused = assert_raises(Requests::Refused) { accept }
    assert_equal "cancelled", @lesson.reload.status
    assert_equal "account_switched_off", @lesson.cancellation.reason
    assert_equal "That request isn't waiting for an answer any more.", refused.message
  end

  # Wei Ling's daughter Mia, and Mia's other parent Jun.
  def family(linked:)
    @lesson.update!(status: "cancelled")
    @other = User.create!(email: "jun.ling@example.sg", name: "Jun Ling", roles: [ "student" ])
    @child = Learner.create!(name: "Mia", birth_year: 2016)
    [ @user, *(@other if linked) ].each { GuardianLink.create!(parent: _1, learner: @child) }
  end

  def waiting_for_a_row
    ActiveRecord::Base.connection.select_value(
      "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock' AND wait_event <> 'advisory'"
    )
  end

  test "both parents close in the same second: the second one sees that the first has gone, and the birth year goes" do
    family(linked: true)
    shut = Queue.new
    go = gate
    first = on_its_own_connection do
      ActiveRecord::Base.transaction do
        Identity::CloseAccount.new(User.find(@user.id), now: now).close!("CLOSE")
        shut << true
        go.pop
      end
    end
    assert shut.pop(timeout: 5), "the first closing never came through"
    second = on_its_own_connection { Identity::CloseAccount.new(User.find(@other.id), now: now).close!("CLOSE") }
    wait_until("the second closing waits for the child") { waiting_for_a_row == 1 }
    go << true

    assert_equal %i[done done], [ first, second ].map { _1.join(15)&.value }
    assert_nil @child.reload.birth_year
  end

  test "somebody becomes a parent through a link while its sender closes: neither stops the other, and the birth year stays" do
    family(linked: false)
    invite = ParentLinks.create(@user, @child, now: now)
    joined = Queue.new
    go = gate
    joining = on_its_own_connection do
      ActiveRecord::Base.transaction do
        ParentLinks.accept(ParentInvite.find(invite.id), User.find(@other.id), now: now)
        joined << true
        go.pop
      end
    end
    assert joined.pop(timeout: 5), "the link was never used"
    closing = on_its_own_connection { close }
    wait_until("the closing waits for the child") { waiting_for_a_row == 1 }
    go << true

    assert_equal %i[done done], [ joining, closing ].map { _1.join(15)&.value }
    assert @user.reload.closed_at
    assert_equal 2016, @child.reload.birth_year, "the child has a parent"
  end
end
