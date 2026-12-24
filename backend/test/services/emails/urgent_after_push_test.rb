require "test_helper"

# People with the app leave the urgent emails (slice 8, piece 11): the email waits for the push of the
# same notice and is left out when that push reached one of the person's phones. Push::Fake stands in
# for Firebase. Marcus pays for his lesson on Sat 12 Dec at 9:00 am.
class EmailsUrgentAfterPushTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include ActionMailer::TestHelper

  def marcus = users(:marcus)

  setup { travel_to t("2026-12-12 08:45") }

  def unpaid = Notify.record(user: marcus, kind: "lesson_unpaid", lesson: lessons(:marcus_today), data: { amount_cents: 8000 })

  # Records the notice, sends its pushes, and runs the email's job once its wait is over. Returns the
  # notice, read again.
  def record_and_wait
    notice = unpaid
    perform_enqueued_jobs(only: PushJob)
    assert_enqueued_with(job: UrgentEmailJob, args: [ notice.id ], at: Emails::Urgent::PUSH_WAIT.from_now)
    travel Emails::Urgent::PUSH_WAIT
    perform_enqueued_jobs(only: UrgentEmailJob)
    notice.reload
  end

  test "a phone that took the push: no email, and the notice says it was left out" do
    give_phone(marcus)
    with_push do |fake|
      notice = record_and_wait

      assert_equal 1, fake.sent.size
      assert_no_enqueued_emails
      assert_nil notice.emailed_at
      assert_equal Time.current, notice.email_skipped_at
    end
  end

  test "a phone that took the push but has turned notifications off since: the email goes" do
    phone = give_phone(marcus)
    with_push do
      notice = unpaid
      perform_enqueued_jobs(only: PushJob)
      phone.update!(allows_notifications: false)
      travel Emails::Urgent::PUSH_WAIT
      perform_enqueued_jobs(only: UrgentEmailJob)

      assert_enqueued_emails 1
      assert notice.reload.emailed_at
      assert_nil notice.email_skipped_at
    end
  end

  test "a push Firebase refused, or a phone it no longer knows: the email goes" do
    give_phone(marcus)
    give_phone(marcus)
    with_push do |fake|
      fake.answer(Push::Result.failed("400 INVALID_ARGUMENT"), Push::Result.failed("404 UNREGISTERED", gone: true))
      record_and_wait

      assert_equal 1, PushDevice.where(user: marcus).count
      assert_enqueued_emails 1
    end
  end

  test "no phone: the email goes at once, as before" do
    give_phone(marcus, allows_notifications: false)
    with_push do |fake|
      notice = nil
      assert_enqueued_emails(1) { notice = unpaid }

      assert_no_enqueued_jobs(only: UrgentEmailJob)
      assert notice.reload.emailed_at
      assert_empty fake.sent
    end
  end

  test "two phones, one that took the push: no email" do
    give_phone(marcus, platform: "ios")
    give_phone(marcus, platform: "android")
    with_push do |fake|
      fake.answer(Push::Result.failed("503 UNAVAILABLE"))
      record_and_wait

      assert_equal [ "failed", "sent" ], PushMessage.where(user: marcus).pluck(:outcome).sort
      assert_no_enqueued_emails
    end
  end

  test "a push recorded only, as on the test site with no Firebase project: the email goes" do
    give_phone(marcus)
    was = Push.current
    Push.current = Push::Recorder.new
    record_and_wait

    assert_equal [ "recorded_only" ], PushMessage.where(user: marcus).pluck(:outcome)
    assert_enqueued_emails 1
  ensure
    Push.current = was
  end

  test "the job run twice sends one email at most, and skipping twice sends none" do
    give_phone(marcus)
    with_push do |fake|
      fake.answer(Push::Result.failed("400 INVALID_ARGUMENT"))
      notice = unpaid
      perform_enqueued_jobs(only: PushJob)
      assert_enqueued_emails(1) { 2.times { UrgentEmailJob.perform_now(notice.id) } }

      clear_enqueued_jobs
      reached = unpaid
      perform_enqueued_jobs(only: PushJob)
      assert_no_enqueued_emails { 2.times { UrgentEmailJob.perform_now(reached.id) } }
    end
  end

  test "someone who pressed the stop link while the email waited gets none" do
    give_phone(marcus)
    with_push do |fake|
      fake.answer(Push::Result.failed("400 INVALID_ARGUMENT"))
      notice = unpaid
      perform_enqueued_jobs(only: PushJob)
      marcus.update!(reminder_emails_stopped_at: Time.current)

      assert_no_enqueued_emails { UrgentEmailJob.perform_now(notice.id) }
      assert_nil notice.reload.emailed_at
    end
  end

  # The email's job, once its wait is over, for a notice whose pushes went (or not) before.
  def wait_and_email
    travel Emails::Urgent::PUSH_WAIT
    perform_enqueued_jobs(only: UrgentEmailJob)
  end

  test "a sign-in that runs out during the wait: the email goes" do
    give_phone(marcus, exp: 3.minutes.from_now)
    with_push do |fake|
      unpaid
      perform_enqueued_jobs(only: PushJob)
      wait_and_email

      assert_equal 1, fake.sent.size
      assert_enqueued_emails 1
    end
  end

  test "no push sent yet when the wait is over, as with a queue that is behind: the email goes" do
    give_phone(marcus)
    with_push do |fake|
      unpaid
      wait_and_email

      assert_empty fake.sent
      assert_enqueued_emails 1
    end
  end

  test "a phone signed out after the push, so it is gone: the email goes" do
    phone = give_phone(marcus)
    with_push do
      unpaid
      perform_enqueued_jobs(only: PushJob)
      phone.allowlisted_jwt.destroy!
      wait_and_email

      assert_not PushDevice.exists?(phone.id)
      assert_enqueued_emails 1
    end
  end

  test "an account switched off during the wait: no email, as its person is told nothing" do
    give_phone(marcus)
    with_push do
      unpaid
      perform_enqueued_jobs(only: PushJob)
      Admin::AccountSwitches.off(marcus, reason: "Asked to be shut out", by: users(:nina), now: Time.current)
      assert_no_enqueued_emails { wait_and_email }
    end
  end

  test "a notice whose push has no words, so nothing was pushed: the email goes" do
    give_phone(marcus)
    with_push do |fake|
      unpaid
      Push::Words.stub(:for, nil) { perform_enqueued_jobs(only: PushJob) }
      wait_and_email

      assert_empty fake.sent
      assert_equal 0, PushMessage.count
      assert_enqueued_emails 1
    end
  end

  test "the job for a notice already emailed at once sends no second email" do
    with_push do
      notice = nil
      assert_enqueued_emails(1) { notice = unpaid }
      assert_no_enqueued_emails { UrgentEmailJob.perform_now(notice.id) }
    end
  end

  test "a fault before the email is queued is tried again, and the next try sends the email" do
    give_phone(marcus)
    with_push do
      notice = unpaid
      Push.stub(:reached?, ->(*) { raise ActiveRecord::ConnectionNotEstablished }) do
        assert_enqueued_with(job: UrgentEmailJob, args: [ notice.id ]) { UrgentEmailJob.perform_now(notice.id) }
      end
      assert_no_enqueued_emails
      assert_nil notice.reload.emailed_at

      assert_enqueued_emails(1) { perform_enqueued_jobs(only: UrgentEmailJob) }
    end
  end

  test "an email that couldn't be queued isn't marked sent, so the next try sends it, once" do
    give_phone(marcus)
    with_push do
      notice = unpaid
      ReminderMailer.stub(:urgent, ->(*) { raise ActiveJob::EnqueueError }) do
        assert_enqueued_with(job: UrgentEmailJob, args: [ notice.id ]) { UrgentEmailJob.perform_now(notice.id) }
      end
      assert_nil notice.reload.emailed_at

      assert_enqueued_emails(1) { perform_enqueued_jobs(only: UrgentEmailJob) }
      assert notice.reload.emailed_at
      assert_no_enqueued_emails { UrgentEmailJob.perform_now(notice.id) }
    end
  end

  def missed_run = Emails::Missed.new(now: Time.current).call

  test "an email the queue refused at once is sent by the next runs, 15 minutes on and only once" do
    notice = ReminderMailer.stub(:urgent, ->(*) { raise ActiveJob::EnqueueError }) { unpaid }
    assert_nil notice.reload.emailed_at

    travel Emails::Missed::AFTER - 1.minute
    assert_no_enqueued_emails { missed_run }
    travel 1.minute
    assert_enqueued_emails(1) { missed_run }
    assert_equal Time.current, notice.reload.emailed_at
    assert_no_enqueued_emails { missed_run }
  end

  test "an email that fails is reported to staff, and the next one goes all the same" do
    first, second = ReminderMailer.stub(:urgent, ->(*) { raise ActiveJob::EnqueueError }) { [ unpaid, unpaid ] }.sort_by(&:id)
    travel Emails::Missed::AFTER
    send_it = Emails::Urgent.method(:after_push)
    failing = ->(notice) { notice == first ? raise(KeyError) : send_it.call(notice) }

    reports = Emails::Urgent.stub(:after_push, failing) { capture_error_reports(KeyError) { missed_run } }
    assert_equal [ "Notification #{first.id}" ], reports.map { _1.context[:email_not_sent] }
    assert_equal [ nil, Time.current ], [ first, second ].map { _1.reload.emailed_at }
  end

  test "an email that failed 3 times is reported to staff" do
    notice = unpaid
    Emails::Urgent.stub(:after_push, ->(*) { raise KeyError }) do
      reports = capture_error_reports(KeyError) { perform_enqueued_jobs { UrgentEmailJob.perform_later(notice.id) } }
      assert_equal [ "Notification #{notice.id}" ], reports.map { _1.context[:email_not_sent] }
    end
  end

  test "the runs leave old news, a notice whose push reached the phone, and one of a kind that isn't emailed" do
    old = ReminderMailer.stub(:urgent, ->(*) { raise ActiveJob::EnqueueError }) { unpaid }
    travel Emails::Missed::UNTIL + 1.minute
    assert_no_enqueued_emails { missed_run }
    assert_nil old.reload.emailed_at

    give_phone(marcus)
    with_push do
      reached = unpaid
      Notify.record(user: marcus, kind: "booking_accepted", lesson: lessons(:marcus_today))
      perform_enqueued_jobs(only: PushJob)
      travel Emails::Missed::AFTER
      assert_no_enqueued_emails { missed_run }
      assert_equal Time.current, reached.reload.email_skipped_at
    end
  end

  test "a price email still goes to someone whose phone got the push of its notice" do
    tennis = CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    give_phone(users(:alex))
    with_push do
      perform_enqueued_jobs { Prices::Change.new(coach_profiles(:daniel), tennis.id, { hourly_rate_cents: 9000 }, now: Time.current).call }

      notice = Notification.find_by!(user: users(:alex), kind: "rate_rise_for_new_bookings")
      assert PushMessage.exists?(notification: notice, outcome: "sent")
      assert_includes ActionMailer::Base.deliveries.map(&:to), [ users(:alex).email ]
      assert notice.reload.emailed_at
    end
  end

  test "nothing is queued during the import from v1, neither at once nor after the wait" do
    notice = Notification.create!(user: marcus, kind: "lesson_unpaid", lesson: lessons(:marcus_today), data: { amount_cents: 8000 })
    give_phone(marcus)
    assert_raises(Import::V1::Quiet::Reached) { Import::V1::Quiet.during { Emails::Urgent.send_for(notice) } }
    assert_no_enqueued_jobs

    assert_raises(Import::V1::Quiet::Reached) { Import::V1::Quiet.during { UrgentEmailJob.perform_now(notice.id) } }
    assert_no_enqueued_jobs
  end
end
