require "test_helper"

# A run of the reminder schedule (slice 8, piece 6): what waits now, one push for each person it is due
# to, the snooze, a made-up run after a sleep and two runs at once. Push::Fake stands in for Firebase.
#
# Daniel's fixtures wait on him on Mon 14 Dec: James Wu's booking (asked Wed 9 Dec, 10:00 am) and Priya
# Lim's (Fri 11 Dec, 9:00 am), both for Tue 15 Dec, 6:00 pm, and Sarah Koh's weekly request (Thu 10 Dec,
# 8:00 pm) from Wed 16 Dec, 7:00 pm. At 8:00 am each has a reminder due.
class RemindersRunTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  def daniel = users(:daniel)

  def run_at(time)
    travel_to(t(time)) { perform_enqueued_jobs { Reminders::Run.new(now: Time.current).call } }
  end

  def words(message) = [ message.kind, message.title, message.body, message.address, message.alarm, message.channel ]

  test "one push for each person, counting everything due and naming the soonest, as an alarm" do
    iphone = give_phone(daniel, platform: "ios")
    android = give_phone(daniel, platform: "android")

    with_push do |fake|
      run_at("2026-12-14 08:00")

      assert_equal [ iphone.id, android.id ].sort, fake.sent.map { _1.first.id }.sort
      assert_equal [ [ "reminder", "3 requests are waiting for your answer",
                       "The soonest: booking request for James Wu's lesson on Tue 15 Dec, 6:00 pm.", "/schedule?show=requests", true, "requests" ] ],
                   fake.sent.map { words(_1.last) }.uniq
      assert_equal [ lessons(:james_wu_request).answer_by ], fake.sent.map { _1.last.expires_at }.uniq, "until the soonest runs out"
      assert_equal [ [ "reminder", true, "sent" ] ] * 2, PushMessage.where(user: daniel).pluck(:kind, :alarm, :outcome)

      run_at("2026-12-14 08:01")
      run_at("2026-12-14 08:29")
      assert_equal 2, fake.sent.size, "nothing more until a thing's next reminder"
    end
  end

  test "a request answered just before the run is left out" do
    give_phone(daniel)
    travel_to(t("2026-12-14 07:59")) { Requests::DeclineBooking.new(coach_profiles(:daniel), lessons(:james_wu_request), now: Time.current).call }

    with_push do |fake|
      run_at("2026-12-14 08:00")

      assert_equal [ "2 requests are waiting for your answer", "The soonest: booking request for Priya Lim's lesson on Tue 15 Dec, 6:00 pm." ],
                   fake.sent.sole.last.then { [ _1.title, _1.body ] }
    end
  end

  test "a coach's snooze holds the reminders on every phone for its 30 minutes, then they come" do
    phones = [ give_phone(daniel, platform: "ios"), give_phone(daniel, platform: "android") ]
    coach_profiles(:daniel).update!(requests_snoozed_until: t("2026-12-14 07:50") + Coach::Requests::SNOOZE)

    with_push do |fake|
      run_at("2026-12-14 08:00")
      run_at("2026-12-14 08:19")
      assert_empty fake.sent

      run_at("2026-12-14 08:20")
      assert_equal phones.map(&:id).sort, fake.sent.map { _1.first.id }.sort
      assert_equal [ "3 requests are waiting for your answer" ], fake.sent.map { _1.last.title }.uniq
    end
  end

  test "after a sleep the reminders missed are made up at the next run, in one push" do
    give_phone(daniel)

    with_push do |fake|
      run_at("2026-12-14 08:00")
      # Asleep until 10:20: James Wu's 10:00 am reminder and Priya Lim's 9:00 am one were missed. Sarah
      # Koh's next is at noon.
      run_at("2026-12-14 10:20")

      assert_equal 2, fake.sent.size
      assert_equal [ "2 requests are waiting for your answer", "The soonest: booking request for James Wu's lesson on Tue 15 Dec, 6:00 pm." ],
                   fake.sent.last.last.then { [ _1.title, _1.body ] }
    end
  end

  test "two runs at once send once" do
    give_phone(daniel)

    with_push do |fake|
      travel_to(t("2026-12-14 08:00")) do
        first = Reminders::Run.new(now: Time.current)
        read = first.plan
        perform_enqueued_jobs { Reminders::Run.new(now: Time.current).call }
        assert_equal 1, fake.sent.size

        assert_empty perform_enqueued_jobs { first.deliver(read) }
      end
      assert_equal 1, fake.sent.size
      assert_equal 3, Reminder.where(user: daniel).count
    end
  end

  test "the student is reminded of the coach's request to move a lesson, as an ordinary notice that opens it" do
    lisa = users(:lisa)
    give_phone(lisa)
    lesson = travel_to(t("2026-12-14 07:00")) do
      Lesson.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: learners(:chloe), payer: lisa,
                     starts_at: t("2026-12-19 11:00"), ends_at: t("2026-12-19 12:00"), location_name: "Condo court, East Coast",
                     status: "confirmed", created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24)
    end
    travel_to(t("2026-12-14 09:00")) do
      RescheduleRequest.create!(lesson: lesson, requested_by: daniel, new_starts_at: t("2026-12-19 15:00"),
                                new_ends_at: t("2026-12-19 16:00"), scope: "this_lesson")
    end

    with_push do |fake|
      run_at("2026-12-14 12:59")
      assert_empty fake.sent

      run_at("2026-12-14 13:00")
      assert_equal [ "reminder", "A request is waiting for your answer", "Daniel's request to move Chloe's lesson on Sat 19 Dec, 11:00 am.",
                     "/my/lessons/#{lesson.id}", false, "reminders" ], words(fake.sent.sole.last)
    end
  end

  test "a lesson link reminds whoever it is for, and opens its page" do
    marcus = users(:marcus)
    give_phone(marcus)
    link = travel_to(t("2026-12-14 09:00")) do
      lesson = Lesson.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: learners(:marcus), payer: marcus,
                              starts_at: t("2026-12-19 11:00"), ends_at: t("2026-12-19 12:00"), location_name: "Kallang Tennis Centre",
                              status: "waiting_for_student", created_via: "payment_link", rate_cents: 8000, cancellation_window_hours: 24)
      LessonLink.create!(coach_profile: coach_profiles(:daniel), lesson: lesson, for_child: false, place_chosen_by: "coach")
    end

    with_push do |fake|
      run_at("2026-12-14 13:00")

      assert_equal [ "A request is waiting for your answer", "Daniel's lesson to accept, Sat 19 Dec, 11:00 am.", link.url, false ],
                   fake.sent.sole.last.then { [ _1.title, _1.body, _1.address, _1.alarm ] }
    end
  end

  test "disagreements get no reminders, on either side" do
    travel_to(t("2026-12-13 09:00")) do
      Disagreement.create!(lesson: lessons(:priya_done), opened_by: users(:priya), side: "student", opened_at: Time.current, reason: "Short")
      Disagreement.create!(lesson: lessons(:mei_nina_completed), opened_by: users(:other_coach), side: "coach", opened_at: Time.current, reason: "Late")
    end
    assert_equal 1, Coach::Requests.waiting_disagreements(coach_profiles(:daniel)).count

    things = travel_to(t("2026-12-14 08:00")) { Reminders::Waiting.new(now: Time.current).things }
    assert_equal %w[booking series], things.map(&:kind).uniq.sort
  end

  # The job runs a few seconds past the minute. Each push must still come at every moment of the
  # schedule, not every other one (fixed 13 Dec 2026: the gap was counted from when a run sent the last).
  test "runs a few seconds past the minute keep the last 3 hours' every 30 minutes" do
    give_phone(daniel)
    recurring_series(:sarah_koh_wednesdays).update!(created_at: t("2026-12-12 20:00")) # still in its first 3 days

    with_push do |fake|
      sent = %w[15:00:07 15:15:07 15:30:07 16:00:07 16:30:07].map do |at|
        run_at("2026-12-15 #{at}")
        fake.sent.size
      end

      assert_equal [ 1, 1, 2, 3, 4 ], sent
      assert_equal [ "3 requests are waiting for your answer", "2 requests are waiting for your answer",
                     "3 requests are waiting for your answer", "2 requests are waiting for your answer" ], fake.sent.map { _1.last.title }
    end
  end

  test "runs a few seconds past the minute keep a weather report's every 10 minutes" do
    give_phone(daniel)
    travel_to(t("2026-12-14 16:30")) do
      lesson = Lesson.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: learners(:priya), payer: users(:priya),
                              starts_at: t("2026-12-14 18:00"), ends_at: t("2026-12-14 19:00"), location_name: "Kallang Tennis Centre",
                              status: "confirmed", created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24)
      StudentWeatherReport.create!(lesson: lesson, reported_by: users(:priya), reported_at: t("2026-12-14 17:00"), status: "waiting")
    end

    with_push do |fake|
      sent = %w[17:10:07 17:15:07 17:20:07 17:30:07 17:40:07].map do |at|
        run_at("2026-12-14 #{at}")
        fake.sent.size
      end

      assert_equal [ 1, 1, 2, 3, 4 ], sent
      assert_equal [ "Weather report for Priya Lim's lesson on Mon 14 Dec, 6:00 pm." ], fake.sent.drop(1).map { _1.last.body }.uniq
    end
  end

  test "runs a few seconds past the minute keep the 4-hourly reminders" do
    give_phone(daniel)
    recurring_series(:sarah_koh_wednesdays).update!(created_at: t("2026-12-12 20:00")) # still in its first 3 days

    with_push do |fake|
      sent = %w[08:00:07 09:00:07 10:00:07 11:00:07 12:00:07].map do |at|
        run_at("2026-12-14 #{at}")
        fake.sent.size
      end

      assert_equal [ 1, 2, 3, 3, 4 ], sent
    end
  end

  test "the push carries only ids through the job queue, and its words are written when it goes" do
    phone = give_phone(daniel)
    travel_to(t("2026-12-14 08:00")) { Reminders::Run.new(now: Time.current).call }

    job = enqueued_jobs.find { _1[:job] == ReminderPushJob }
    user_id, device_id, about = ActiveJob::Arguments.deserialize(job[:args])
    assert_equal [ daniel.id, phone.id ], [ user_id, device_id ]
    assert_equal [ [ "booking", lessons(:james_wu_request).id ], [ "booking", lessons(:priya_request).id ],
                   [ "series", recurring_series(:sarah_koh_wednesdays).id ] ].sort, about.sort
    assert_no_match(/James|Priya|Sarah/, job[:args].to_json)

    travel_to(t("2026-12-14 08:01")) { Requests::DeclineBooking.new(coach_profiles(:daniel), lessons(:james_wu_request), now: Time.current).call }
    with_push do |fake|
      travel_to(t("2026-12-14 08:02")) { perform_enqueued_jobs(only: ReminderPushJob) }

      assert_equal [ "2 requests are waiting for your answer", "The soonest: booking request for Priya Lim's lesson on Tue 15 Dec, 6:00 pm." ],
                   fake.sent.sole.last.then { [ _1.title, _1.body ] }
    end
  end

  test "nothing goes once everything in the reminder is answered before it goes" do
    give_phone(daniel)
    travel_to(t("2026-12-15 18:30")) { Reminders::Run.new(now: Time.current).call }
    assert_enqueued_jobs 1, only: ReminderPushJob
    recurring_series(:sarah_koh_wednesdays).update!(status: "declined")

    with_push do |fake|
      travel_to(t("2026-12-15 18:31")) { perform_enqueued_jobs(only: ReminderPushJob) }

      assert_empty fake.sent
      assert_equal 0, PushMessage.count
    end
  end

  test "a fault with one person's reminder holds up nobody else's, and doesn't use theirs up" do
    lisa = users(:lisa)
    give_phone(daniel)
    give_phone(lisa)
    lesson = travel_to(t("2026-12-14 07:00")) do
      Lesson.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: learners(:chloe), payer: lisa,
                     starts_at: t("2026-12-19 11:00"), ends_at: t("2026-12-19 12:00"), location_name: "Condo court, East Coast",
                     status: "confirmed", created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24)
    end
    travel_to(t("2026-12-14 09:00")) do
      RescheduleRequest.create!(lesson: lesson, requested_by: daniel, new_starts_at: t("2026-12-19 15:00"),
                                new_ends_at: t("2026-12-19 16:00"), scope: "this_lesson")
    end
    words = Reminders::Words.method(:message)
    failing = ->(things, user) { user.id == lisa.id ? raise(ArgumentError) : words.call(things, user) }

    with_push do |fake|
      reports = Reminders::Words.stub(:message, failing) do
        capture_error_reports(ArgumentError) do
          travel_to(t("2026-12-14 13:00")) { perform_enqueued_jobs(only: ReminderPushJob) { Reminders::Run.new(now: Time.current).call } }
        end
      end
      assert_equal [ "User #{lisa.id}" ], reports.map { _1.context[:not_reminded] }, "staff hear of it"
      assert_equal [ daniel.id ], fake.sent.map { _1.first.user_id }
      assert_not Reminder.exists?(user: lisa)

      run_at("2026-12-14 13:01")
      assert_equal [ daniel.id, lisa.id ], fake.sent.map { _1.first.user_id }
    end
  end

  test "a reminder whose moment can't be worked out is left out and staff hear of it; the others still go" do
    bad = lessons(:james_wu_request)
    moment = Reminders::Schedule.method(:due_moment)
    failing = ->(thing, **options) { thing.record_id == bad.id ? raise(ArgumentError) : moment.call(thing, **options) }

    due = nil
    reports = Reminders::Schedule.stub(:due_moment, failing) do
      capture_error_reports(ArgumentError) { due = Reminders::Run.new(now: t("2026-12-14 08:00")).plan }
    end
    assert_equal [ "booking #{bad.id}" ], reports.map { _1.context[:not_reminded] }.uniq
    left = due.flat_map(&:things).map(&:record_id)
    assert_not_includes left, bad.id
    assert_includes left, lessons(:priya_request).id
  end

  test "a record that can't be read is left out, not everything after it" do
    bad = lessons(:james_wu_request)
    waiting = Reminders::Waiting.new(now: t("2026-12-14 08:00"))
    waiting.define_singleton_method(:thing) do |kind, record, *rest|
      raise ArgumentError if record.id == bad.id

      super(kind, record, *rest)
    end

    things = nil
    assert_error_reported(ArgumentError) { things = waiting.things }
    assert_equal [ lessons(:priya_request).id, recurring_series(:sarah_koh_wednesdays).id ].sort,
                 things.select { _1.user_id == daniel.id }.map(&:record_id).sort
  end

  test "weekly lesson links find their first lessons in one query, however many there are" do
    queries = ->(count) do
      LessonLink.delete_all
      Array.new(count) { weekly_link }
      counted = 0
      counter = ->(*, payload) { counted += 1 unless payload[:name] == "SCHEMA" || payload[:sql].start_with?("SAVEPOINT", "RELEASE") }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
        travel_to(t("2026-12-14 08:00")) { Reminders::Waiting.new(now: Time.current).things }
      end
      counted
    end

    assert_equal queries.(1), queries.(3)
    links = travel_to(t("2026-12-14 08:00")) { Reminders::Waiting.new(now: Time.current).things.select { _1.kind == "link" } }
    assert_equal [ t("2026-12-16 19:00") ] * 3, links.map(&:lesson_at)
  end

  # A weekly lesson link from Daniel for Wednesdays at 7:00 pm, from Wed 16 Dec, sent to Marcus.
  def weekly_link
    series = recurring_series(:sarah_koh_wednesdays).dup
    series.update!(status: "waiting_for_student", learner: learners(:marcus), payer: users(:marcus))
    [ 16, 23 ].each do |day|
      Lesson.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: learners(:marcus), payer: users(:marcus),
                     recurring_series: series, series_usual_starts_at: t("2026-12-#{day} 19:00"),
                     starts_at: t("2026-12-#{day} 19:00"), ends_at: t("2026-12-#{day} 20:00"),
                     location_name: "Condo court, Tiong Bahru", status: "waiting_for_student", created_via: "payment_link",
                     rate_cents: 8000, cancellation_window_hours: 24)
    end
    LessonLink.create!(coach_profile: coach_profiles(:daniel), recurring_series: series, for_child: false, place_chosen_by: "coach")
  end

  test "nothing during the v1 import" do
    give_phone(daniel)

    with_push do |fake|
      Import::V1::Quiet.during { run_at("2026-12-14 08:00") }

      assert_empty fake.sent
      assert_equal 0, Reminder.count
    end
  end
end
