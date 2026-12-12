require "test_helper"

# Switching an account off while the person is booking a coach they have never booked (spec,
# "Accounts that are switched off"). The switch and each booking have their own database connection,
# as they do for real, so this test runs outside a transaction and clears up after itself.
#
# The order that used to deadlock: the first booking with Mei is still open when the switch starts,
# so Mei isn't among the coaches it locks. A second booking then holds Mei's lock and needs the
# login's row (its new lesson points at it), while the switch holds that row and wants Mei's lock.
class SwitchedOffLocksTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  def now = t("2026-12-12 08:45")
  def mei = coach_profiles(:mei)

  setup do
    @threads = []
    @gates = []
    @user = User.create!(email: "wei.ling@example.sg", name: "Wei Ling", password: "correct-horse", roles: [ "student" ])
    @learner = Learner.create!(name: "Wei Ling", user: @user)
  end

  # Whatever happened, no thread is left holding a coach's lock for the tests that follow.
  teardown do
    @gates.each(&:close)
    @threads.each { _1.join(15) || _1.kill }
    lessons = Lesson.where(payer_id: @user.id)
    [ Notification, LessonEvent, Cancellation ].each { _1.where(lesson_id: lessons.select(:id)).delete_all }
    lessons.delete_all
    AccountSwitch.where(user_id: @user.id).delete_all
    @learner.delete
    @user.delete
  end

  def on_its_own_connection(&work)
    thread = Thread.new do
      Rails.application.executor.wrap(&work)
      :done
    rescue ActiveRecord::ActiveRecordError => e
      e.class.name
    end
    @threads << thread
    thread
  end

  # What a thread waits at until the test lets it go on.
  def gate = Queue.new.tap { @gates << _1 }

  def lesson_with(coach, starts_at)
    Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: @learner, payer: @user, starts_at: starts_at,
                   ends_at: starts_at + 1.hour, status: "waiting_for_coach", created_via: "student_booking", rate_cents: 8000,
                   cancellation_window_hours: 24)
  end

  # A booking with Mei, as Requests::Book makes one: her lock first, then the lesson.
  def book(starts_at, made: nil, go: nil)
    on_its_own_connection do
      CoachLock.with(mei) do
        lesson_with(mei, starts_at)
        made&.push(true)
        go&.pop
      end
    end
  end

  # Holds a coach's lock, as a booking of theirs that is still going through does, until `go`.
  def hold_lock_of(coach, go)
    held = Queue.new
    thread = on_its_own_connection do
      CoachLock.with(coach) do
        held << true
        go.pop
      end
    end
    assert held.pop(timeout: 5), "the lock was never taken"
    thread
  end

  def switch_off = on_its_own_connection { Admin::AccountSwitches.off(User.find(@user.id), reason: "Asked to be shut out", by: users(:nina), now: now) }

  # Asked afresh each time: the same question twice is otherwise answered from the query cache.
  def wait_until(what)
    100.times do
      return if ActiveRecord::Base.uncached { yield }

      sleep 0.05
    end
    flunk "never happened: #{what}"
  end

  # How many connections to this database are waiting for a coach's lock.
  def waiting_for_a_coach
    ActiveRecord::Base.connection.select_value(
      "SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND NOT granted " \
      "AND database = (SELECT oid FROM pg_database WHERE datname = current_database())"
    )
  end

  def open_lessons = Lesson.where(payer_id: @user.id, status: Lesson::OPEN_STATUSES)

  test "switching off while two bookings with a new coach go through stops nobody, and what got past is closed after" do
    made = Queue.new
    go = gate
    first = book(t("2026-12-20 10:00"), made: made, go: go)
    assert made.pop(timeout: 5), "the first booking never got Mei's lock"

    switch = switch_off
    sleep 0.3
    second = book(t("2026-12-21 10:00"))
    # The first booking's new lesson points at the login's row, and that doesn't hold the switch up.
    switched_at_once = !switch.join(2).nil?
    go << true

    threads = [ first, switch, second ]
    assert threads.all? { _1.join(15) }, "something is still waiting for a lock"
    assert_equal [ :done, :done, :done ], threads.map(&:value)
    assert switched_at_once, "the switch waited for a booking that was still going through"
    assert Identity::Access.refused?(@user.reload)

    # A booking let through after the account was read as on is closed by the jobs' safety net.
    lessons = Lesson.where(payer_id: @user.id)
    assert_equal 2, lessons.count
    assert SwitchedOff.sweep(@user, now: now)
    assert_empty lessons.where(status: Lesson::OPEN_STATUSES)
    assert_equal [ "account_switched_off" ] * 2, Cancellation.where(lesson_id: lessons.select(:id)).pluck(:reason)
  end

  # The switch has read which coaches to lock (Daniel) and is waiting for his lock when a booking with
  # Mei goes through. Mei's lock is then busy too.
  test "a coach booked while the switch waits isn't touched without their lock, and is closed before the switch is done" do
    with_daniel = lesson_with(coach_profiles(:daniel), t("2026-12-15 10:00"))
    daniel_go = gate
    daniel_busy = hold_lock_of(coach_profiles(:daniel), daniel_go)
    switch = switch_off
    wait_until("the switch waits for Daniel's lock") { waiting_for_a_coach == 1 }

    with_mei = lesson_with(mei, t("2026-12-20 10:00"))
    mei_go = gate
    mei_busy = hold_lock_of(mei, mei_go)
    daniel_go << true

    # Off, with Daniel's lesson cancelled, without waiting for Mei's lock while it held the login's row.
    wait_until("the account is off") { Identity::Access.refused_now?(@user) }
    assert_equal "cancelled", with_daniel.reload.status
    assert_equal "waiting_for_coach", with_mei.reload.status, "nothing of Mei's is changed while her lock is someone else's"
    assert switch.alive?, "the switch waits for Mei's lock before it reports done"

    mei_go << true
    threads = [ switch, daniel_busy, mei_busy ]
    assert threads.all? { _1.join(15) }, "something is still waiting for a lock"
    assert_equal [ :done, :done, :done ], threads.map(&:value)
    assert_empty open_lessons
    assert_equal "account_switched_off", with_mei.reload.cancellation.reason
  end
end
