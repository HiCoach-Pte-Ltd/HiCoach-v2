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
end
