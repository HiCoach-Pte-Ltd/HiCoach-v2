require "test_helper"
require "support/own_connections"

# A coach closes their account while a booking with them is going through (spec, "A coach who
# leaves"; Joshua, 21 Dec 2026: "if they have outstanding, they cannot close their account"). The
# booking and the closing each have their own database connection, as they do for real, so this test
# runs outside a transaction and clears up after itself.
class CoachCloseAccountLocksTest < ActiveSupport::TestCase
  include OwnConnections

  self.use_transactional_tests = false

  def now = t("2026-12-12 08:45")

  setup do
    @user = User.create!(email: "wei.ling.coach@example.sg", name: "Wei Ling", password: "correct-horse", roles: [ "coach" ])
    @coach = CoachProfile.create!(user: @user, slug: "wei-ling")
  end

  teardown do
    finish_threads
    lessons = Lesson.where(coach_profile_id: @coach.id)
    [ Notification, LessonEvent ].each { _1.where(lesson_id: lessons.select(:id)).delete_all }
    lessons.delete_all
    @coach.delete
    @user.delete
  end

  # A lesson being confirmed with the coach, as Requests::Accept and Lessons::BookConfirmed do it:
  # the coach's lock first, then the lesson.
  def confirm_a_lesson(made, go)
    on_its_own_connection do
      CoachLock.with(@coach) do
        Lesson.create!(coach_profile: @coach, sport: sports(:tennis), learner: learners(:priya), payer: users(:priya),
                       starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00"), status: "confirmed",
                       created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24)
        made << true
        go.pop
      end
    end
  end

  test "closing waits for a booking that is going through, then is refused because that lesson is outstanding" do
    made = Queue.new
    go = gate
    booking = confirm_a_lesson(made, go)
    assert made.pop(timeout: 5), "the booking never got the coach's lock"

    answer = Queue.new
    closing = on_its_own_connection do
      Coach::CloseAccount.new(CoachProfile.find(@coach.id), now: now).close!("CLOSE")
      answer << :closed
    rescue Requests::Refused => e
      answer << e.code
    end
    wait_until("the closing waits for the coach's lock") { waiting_for_a_coach == 1 }
    assert_nil @user.reload.closed_at, "the account closed past a booking that was going through"

    go << true
    assert booking.join(5)
    assert closing.join(5)
    assert_equal "close_outstanding", answer.pop(timeout: 5)
    assert_nil @user.reload.closed_at
    assert_equal 1, Lesson.where(coach_profile_id: @coach.id, status: "confirmed").count
  end

  test "with the lock free, the same coach closes" do
    assert_equal({ notice: "Your HiCoach account is closed." }, Coach::CloseAccount.new(@coach, now: now).close!("CLOSE"))
    assert_equal now, @user.reload.closed_at
  end
end
