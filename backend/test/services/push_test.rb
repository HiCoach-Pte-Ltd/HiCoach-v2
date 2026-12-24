require "test_helper"

# Which phones a notice is pushed to, when, and what is recorded (slice 8, piece 3). Push::Fake
# stands in for Firebase; nothing leaves the test.
class PushTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  # Before Priya's request runs out: a push about one that has isn't sent.
  setup { travel_to t("2026-12-12 08:45") }

  def daniel = users(:daniel)
  def request = lessons(:priya_request)

  def booking_requested
    Notify.record(user: daniel, kind: "booking_requested", lesson: request,
                  data: { starts_at: request.starts_at.iso8601, ends_at: request.ends_at.iso8601, learner_name: "Priya Lim" })
  end

  test "a booking request goes to each of the coach's phones as an alarm, and each push is recorded" do
    travel_to t("2026-12-12 08:45")
    iphone = give_phone(daniel, platform: "ios")
    android = give_phone(daniel, platform: "android")
    give_phone(users(:priya))

    with_push do |fake|
      notification = perform_enqueued_jobs { booking_requested }

      assert_equal [ iphone, android ].map(&:id).sort, fake.sent.map { _1.first.id }.sort
      message = fake.sent.first.last
      assert_equal [ "booking_requested", "Booking request", "Priya Lim asked for a lesson on Tue 15 Dec, 6:00 pm.", "/schedule?show=requests", true, notification.id ],
                   [ message.kind, message.title, message.body, message.address, message.alarm, message.notice ]

      rows = PushMessage.where(notification: notification).order(:created_at).to_a
      assert_equal [ iphone, android ].map(&:id).sort, rows.map(&:push_device_id).sort
      assert rows.all? { _1.user == daniel && _1.outcome == "sent" && _1.alarm && _1.title == "Booking request" }
      assert_equal "/schedule?show=requests", rows.first.address
    end
  end

  test "a push sent after the lesson moved, a try again say, still says the time the notice was about" do
    travel_to t("2026-12-12 08:45")
    give_phone(daniel)
    give_phone(users(:priya))

    with_push do |fake|
      booking_requested
      Notify.record(user: users(:priya), kind: "booking_accepted", lesson: request)
      request.update!(starts_at: t("2026-12-17 17:00"), ends_at: t("2026-12-17 18:00"))
      perform_enqueued_jobs

      assert_equal [ "Priya Lim asked for a lesson on Tue 15 Dec, 6:00 pm.", "Daniel accepted your lesson on Tue 15 Dec, 6:00 pm." ],
                   fake.sent.map { _1.last.body }
    end
  end

  test "kept waiting past the moment it was about, a payment to approve is neither pushed nor emailed, and rain isn't pushed" do
    travel_to t("2026-12-14 17:00")
    lisa, chloes = users(:lisa), create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-15 18:00"), ends_at: t("2026-12-15 19:00"))
    [ daniel, lisa ].each { give_phone(_1) }

    { "the jobs run on time" => [ "2026-12-14 17:30", 2, 1 ], "the jobs were stopped for 3 hours" => [ "2026-12-14 20:00", 0, 0 ] }.each do |what, (at, pushes, emails)|
      with_push do |fake|
        travel_to t("2026-12-14 17:00")
        notice = Notify.record(user: lisa, kind: "lesson_needs_approval", lesson: chloes, data: { approve_by: t("2026-12-14 18:00").iso8601, amount_cents: 8000 })
        Notify.record(user: daniel, kind: "rain_before_lesson", lesson: chloes, data: { starts_at: t("2026-12-14 18:00").iso8601 })
        travel_to t(at)
        ActionMailer::Base.deliveries.clear
        perform_enqueued_jobs(only: PushJob)
        ReminderMailer.urgent(notice).deliver_now
        assert_equal [ pushes, emails ], [ fake.sent.size, ActionMailer::Base.deliveries.size ], what
        clear_enqueued_jobs
      end
    end
  end

  test "a push that stopped being useful before it could go isn't sent: the push log says so, the notice stays, and no try follows" do
    phone = give_phone(daniel)
    with_push do |fake|
      notice = booking_requested
      travel_to notice.lesson.answer_by
      perform_enqueued_jobs(only: PushJob)

      assert_empty fake.sent
      assert_equal [ [ notice.id, phone.id, "expired", nil ] ], PushMessage.pluck(:notification_id, :push_device_id, :outcome, :answer)
      assert_not Push.reached?(notice)
      assert Notification.exists?(notice.id)
      assert_no_enqueued_jobs only: PushJob
    end
  end

  test "a push Firebase never took is reported after its last try, so staff hear that no phone rings" do
    give_phone(daniel)
    booking_requested
    busy = ->(*, **) { raise Push::Busy, "Firebase answered 503" }
    Push.stub(:deliver, busy) do
      3.times { assert_no_error_reported { perform_enqueued_jobs(only: PushJob) } }
      assert_error_reported(Push::Busy) { perform_enqueued_jobs(only: PushJob) }
    end
    assert_no_enqueued_jobs only: PushJob
  end

  test "with Firebase down staff are told once, not for each push, and again only after a push got through" do
    phone = give_phone(daniel)
    down = Push::Result.failed("503 UNAVAILABLE", again: true)
    given_up = lambda do |fake|
      fake.answer(*[ down ] * 4)
      notification = booking_requested
      capture_error_reports(Push::Busy) { 4.times { perform_enqueued_jobs(only: PushJob) } }.size.tap { assert_equal 4, PushMessage.where(notification: notification).count }
    end
    with_push do |fake|
      assert_equal [ 1, 0, 0 ], 3.times.map { given_up.call(fake) }
      PushJob.perform_now(booking_requested.id, phone.id)
      clear_enqueued_jobs
      assert_equal 1, given_up.call(fake)
    end
  end

  test "a push Firebase refuses for HiCoach's own fault is reported at once, and one to a phone it no longer knows isn't" do
    give_phone(daniel)
    with_push do |fake|
      fake.answer(Push::Result.failed("401 THIRD_PARTY_AUTH_ERROR"), Push::Result.failed("404 UNREGISTERED", gone: true))
      booking_requested
      assert_error_reported(Push::Refused) { perform_enqueued_jobs(only: PushJob) }
      assert PushDevice.exists?(user: daniel)

      booking_requested
      assert_no_error_reported { perform_enqueued_jobs(only: PushJob) }
      assert_not PushDevice.exists?(user: daniel)
    end
  end

  test "a switched-off account's cancelled lesson is never pushed" do
    give_phone(users(:priya))

    with_push do |fake|
      perform_enqueued_jobs do
        Notify.record(user: users(:priya), kind: "lesson_cancelled_account_off", lesson: request)
      end

      assert_empty fake.sent
      assert_equal 0, PushMessage.count
    end
  end

  test "nothing is queued for a notice whose transaction rolls back" do
    give_phone(daniel)

    ApplicationRecord.transaction(requires_new: true) do
      booking_requested
      raise ActiveRecord::Rollback
    end

    assert_no_enqueued_jobs(only: PushJob)
  end

  test "a sign-in whose 30 days have run out, and a phone that doesn't allow notifications, get nothing" do
    allowed = give_phone(daniel)
    give_phone(daniel, exp: 1.minute.ago)
    give_phone(daniel, allows_notifications: false)

    with_push do |fake|
      perform_enqueued_jobs { booking_requested }

      assert_equal [ allowed.id ], fake.sent.map { _1.first.id }
    end
  end

  test "a phone that turns notifications off, or whose sign-in runs out, before its push goes gets nothing" do
    turned_off = give_phone(daniel)
    running_out = give_phone(daniel, exp: 10.minutes.from_now)

    with_push do |fake|
      booking_requested
      turned_off.update!(allows_notifications: false)
      travel(20.minutes) { perform_enqueued_jobs(only: PushJob) }

      assert_empty fake.sent
      assert PushDevice.exists?(running_out.id)
    end
  end

  test "with no Firebase project, a push is recorded only" do
    phone = give_phone(daniel)
    notification = booking_requested
    was = Push.current

    Push.current = Push::Recorder.new
    Push.deliver(notification, phone)

    row = PushMessage.find_by!(notification: notification)
    assert_equal [ "recorded_only", nil, phone.id ], [ row.outcome, row.answer, row.push_device_id ]
  ensure
    Push.current = was
  end

  test "a phone Firebase no longer knows is removed; its push is kept, without it" do
    phone = give_phone(daniel)
    notification = booking_requested

    with_push do |fake|
      fake.answer(Push::Result.failed("404 UNREGISTERED Requested entity was not found.", gone: true))
      Push.deliver(notification, phone)
    end

    assert_not PushDevice.exists?(phone.id)
    row = PushMessage.find_by!(notification: notification)
    assert_equal [ "failed", "404 UNREGISTERED Requested entity was not found.", nil ], [ row.outcome, row.answer, row.push_device_id ]
  end

  test "any other fault while sending is recorded as failed, and the job still fails" do
    phone = give_phone(daniel)
    notification = booking_requested

    Push::Words.stub(:for, ->(*) { raise KeyError, "key not found: :learner_name" }) do
      assert_raises(KeyError) { PushJob.perform_now(notification.id, phone.id) }
    end

    row = PushMessage.find_by!(notification: notification)
    assert_equal [ "failed", "KeyError: key not found: :learner_name", phone.id, "booking_requested" ],
                 [ row.outcome, row.answer, row.push_device_id, row.kind ]
  end

  test "a chat message's push or a reminder given up is reported too, once for all of them" do
    busy = ->(*) { raise Push::Busy, "Couldn't sign in to Firebase" }
    { ChatPushJob => Message, ReminderPushJob => User, ScheduledPushJob => User }.each do |job_class, looked_up|
      Outage.over("firebase")
      reports = capture_error_reports(Push::Busy) do
        2.times do
          job = job_class.new(*Array.new(job_class.instance_method(:perform).arity, "1"))
          job.exception_executions = { "[Push::Busy]" => 3 } # its fourth and last try
          looked_up.stub(:find_by, busy) { job.perform_now }
        end
      end
      assert_equal [ "No phone is told of anything" ], reports.map { _1.context[:what_it_means][/\A[^:]+/] }, job_class.name
    end
  end

  test "a busy Firebase is tried again later, and each try is recorded" do
    phone = give_phone(daniel)
    notification = booking_requested
    clear_enqueued_jobs

    with_push do |fake|
      fake.answer(Push::Result.failed("503 UNAVAILABLE", again: true))
      assert_enqueued_with(job: PushJob, args: [ notification.id, phone.id ]) { PushJob.perform_now(notification.id, phone.id) }
      perform_enqueued_jobs(only: PushJob)

      assert_equal 2, fake.sent.size
    end
    assert_equal %w[failed sent], PushMessage.where(notification: notification).order(:created_at, :outcome).pluck(:outcome)
    assert PushDevice.exists?(phone.id)
  end

  test "the sender is Firebase when FCM_PROJECT is set, the recorder outside tests when it isn't, and the fake in tests" do
    ENV["FCM_PROJECT"] = "hicoach-test"
    assert_instance_of Push::Fcm, Push.build
    ENV.delete("FCM_PROJECT")
    assert_instance_of Push::Fake, Push.build
    Rails.stub(:env, ActiveSupport::EnvironmentInquirer.new("production")) { assert_instance_of Push::Recorder, Push.build }
  ensure
    ENV.delete("FCM_PROJECT")
  end
end
