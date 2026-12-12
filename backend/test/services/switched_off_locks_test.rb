require "test_helper"

# Switching an account off while its bookings are going through (spec, "Accounts that are switched
# off"). The switch and each booking have their own database connection, as they do for real, so this
# test runs outside a transaction and clears up after itself.
#
# The switch itself takes no coach's lock, so no booking can hold it up or deadlock with it. What it
# has booked is closed after, one record at a time under that coach's lock, and the job that runs
# every minute closes what was booked in that very moment.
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
    weekly = RecurringSeries.where(payer_id: @user.id)
    [ Notification, LessonEvent, Cancellation ].each { _1.where(lesson_id: lessons.select(:id)).delete_all }
    Notification.where(recurring_series_id: weekly.select(:id)).delete_all
    lessons.delete_all
    weekly.delete_all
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

  # The every-minute job, at the sample time. It runs here outside a transaction, so what it does to
  # anyone else's rows would stay: it must change nothing but this account's.
  def run_the_job
    others = -> { [ Cancellation, LessonEvent, Notification ].map { _1.where.not(lesson_id: Lesson.where(payer_id: @user.id).select(:id)).count } }
    before = others.call
    travel_to(now) { LapseRequestsJob.perform_now }
    assert_equal before, others.call, "the job changed something that isn't this account's"
  end

  # A job, and a request, answer a question they have asked before from memory until their own
  # connection writes. The switch is thrown on another connection.
  test "where money moves the switch is read from the database, not from what a job read a moment ago" do
    ActiveRecord::Base.cache do
      assert_not Identity::Access.refused_now?(@user)
      assert on_its_own_connection { User.where(id: @user.id).update_all(switched_off_at: now) }.join(5)

      assert Identity::Access.refused_now?(@user)
      assert_raises(Payments::AccountOff) { Identity::Access.check_payer!(@user) }
    end
  end

  # The first booking with Mei is still going through when the switch is thrown, and a second one
  # follows it: neither is seen by the switch.
  test "switching off while two bookings go through waits for neither, and the job closes what got past" do
    made = Queue.new
    go = gate
    first = book(t("2026-12-20 10:00"), made: made, go: go)
    assert made.pop(timeout: 5), "the first booking never got Mei's lock"

    switch = switch_off
    assert switch.join(5), "the switch waited for a booking that was still going through"
    assert Identity::Access.refused?(@user.reload)
    second = book(t("2026-12-21 10:00"))
    go << true

    threads = [ first, switch, second ]
    assert threads.all? { _1.join(15) }, "something is still waiting for a lock"
    assert_equal [ :done, :done, :done ], threads.map(&:value)
    assert_equal 2, open_lessons.count, "both bookings went through after the account was read as on"

    run_the_job
    assert_empty open_lessons
    assert_equal [ "account_switched_off" ] * 2, Cancellation.where(lesson_id: Lesson.where(payer_id: @user.id).select(:id)).pluck(:reason)
  end

  # Daniel's lock is busy when the switch is thrown: one of his bookings is going through.
  test "the account is off at once though a coach's lock is busy, and that coach's lesson is closed only under their lock" do
    with_daniel = lesson_with(coach_profiles(:daniel), t("2026-12-15 10:00"))
    daniel_go = gate
    daniel_busy = hold_lock_of(coach_profiles(:daniel), daniel_go)
    switch = switch_off

    wait_until("the account is off") { Identity::Access.refused_now?(@user) }
    wait_until("the switch waits for Daniel's lock") { waiting_for_a_coach == 1 }
    assert_equal "waiting_for_coach", with_daniel.reload.status, "nothing of Daniel's is changed while his lock is someone else's"
    assert switch.alive?, "the switch waits for Daniel's lock before it reports done"
    assert_equal [ "switched_off" ], AccountSwitch.where(user_id: @user.id).pluck(:action)

    # A booking with Mei goes through meanwhile: the switch has already read what there is to close.
    with_mei = lesson_with(mei, t("2026-12-20 10:00"))
    daniel_go << true
    threads = [ switch, daniel_busy ]
    assert threads.all? { _1.join(15) }, "something is still waiting for a lock"
    assert_equal [ :done, :done ], threads.map(&:value)
    assert_equal "account_switched_off", with_daniel.reload.cancellation.reason
    assert_equal "waiting_for_coach", with_mei.reload.status

    run_the_job
    assert_empty open_lessons
    assert_equal "account_switched_off", with_mei.reload.cancellation.reason
  end

  # The switch closes a lesson and a weekly request while the job that runs every minute closes the
  # same two. Each closing reads them before it gets Daniel's lock.
  test "two closings at once close a lesson and a weekly lesson once, and tell the coach once for each" do
    daniel = coach_profiles(:daniel)
    lesson = lesson_with(daniel, t("2026-12-15 10:00"))
    weekly = RecurringSeries.create!(coach_profile: daniel, sport: sports(:tennis), learner: @learner, payer: @user, weekday: 4,
                                     start_minute: 600, duration_minutes: 60, starts_on: Date.new(2026, 12, 17), rate_cents: 8000)
    User.where(id: @user.id).update_all(switched_off_at: now)
    go = gate
    busy = hold_lock_of(daniel, go)
    closed = Queue.new
    closings = 2.times.map { on_its_own_connection { closed << SwitchedOff.close(User.find(@user.id), now: now) } }
    wait_until("both wait for Daniel's lock") { waiting_for_a_coach == 2 }
    go << true

    assert [ busy, *closings ].all? { _1.join(15) }, "something is still waiting for a lock"
    assert_equal [ true, true ], [ closed.pop, closed.pop ], "the one that came second found them closed, and that is no failure"
    assert_equal [ "cancelled", "cancelled" ], [ lesson.reload.status, weekly.reload.status ]
    assert_equal 1, Cancellation.where(lesson_id: lesson.id).count
    assert_equal 1, Notification.where(lesson_id: lesson.id, kind: SwitchedOff::NOTICE).count
    assert_equal 1, Notification.where(recurring_series_id: weekly.id, kind: SwitchedOff::NOTICE).count
  end

  # Staff have HiCoach pay Mei for a lesson the account isn't charged for (SwitchedOff.cover). If the
  # account could be switched on in the middle, the charging job could take the hold and pay Mei too,
  # before the cover is saved.
  test "an account can't be switched on while HiCoach is paying the coach for one of its lessons" do
    staff = StaffMember.create!(email: "nina@hicoach.app", user: users(:nina), approves_payouts: true)
    lesson = Lesson.create!(coach_profile: mei, sport: sports(:tennis), learner: @learner, payer: @user, starts_at: now - 2.hours,
                            ends_at: now - 1.hour, status: "confirmed", created_via: "student_booking", rate_cents: 8000,
                            cancellation_window_hours: 24)
    User.where(id: @user.id).update_all(switched_off_at: now)
    inside = Queue.new
    go = gate
    with_payments do
      # The cover stops once it has read that the account is off, before it records anything.
      record = Payments::Unpaid.method(:record)
      paused = lambda do |*args, **options|
        inside << true
        go.pop
        record.call(*args, **options)
      end
      Payments::Unpaid.stub(:record, paused) do
        covering = on_its_own_connection { SwitchedOff.cover(Lesson.find(lesson.id), by: users(:nina), now: now) }
        assert inside.pop(timeout: 5), "the cover never got that far"
        switching_on = on_its_own_connection { Admin::AccountSwitches.on(User.find(@user.id), by: users(:nina), now: now) }
        wait_until("switching on waits for the cover") do
          ActiveRecord::Base.connection.select_value("SELECT count(*) FROM pg_locks WHERE NOT granted AND locktype IN ('transactionid', 'tuple')").positive?
        end
        assert Identity::Access.refused_now?(@user)
        go << true
        assert [ covering, switching_on ].all? { _1.join(15) }, "something is still waiting for a lock"
        assert_equal [ :done, :done ], [ covering.value, switching_on.value ]
      end
    end
    assert_not Identity::Access.refused_now?(@user)
    assert_equal "completed", lesson.reload.status
    assert UnpaidCharge.find_by!(lesson_id: lesson.id).covered?
  ensure
    # Whatever failed, the cover finishes before what it wrote is deleted.
    @gates.each(&:close)
    @threads.each { _1.join(15) }
    if lesson
      CoachEarning.where(lesson_id: lesson.id).delete_all
      UnpaidCharge.where(lesson_id: lesson.id).delete_all
    end
    staff&.delete
  end
end
