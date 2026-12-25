require "test_helper"

# The student's lesson reminder (slice 8, piece 7): a day before free cancelling ends, to everyone who
# can cancel, moved to 8 pm the evening before when it would fall at night. Push::Fake stands in for
# Firebase. Most lessons here are Marcus's with Daniel on Sat 19 Dec, 9:00 am, made on Mon 14 Dec; only
# people given a phone are sent anything, so the fixtures' own lessons stay out of the counts.
class RemindersComingTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  Coming = Reminders::Coming

  def marcus = users(:marcus)
  def lisa = users(:lisa)

  def lesson(starts_at: "2026-12-19 09:00", hours: 24, minute: nil, made_at: "2026-12-14 10:00", learner: learners(:marcus), payer: marcus)
    travel_to(t(made_at)) do
      Lesson.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: learner, payer: payer,
                     starts_at: t(starts_at), ends_at: t(starts_at) + 1.hour, location_name: "Kallang Tennis Centre",
                     status: "confirmed", created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: hours,
                     cancellation_night_before_minute: minute)
    end
  end

  def run_at(time)
    travel_to(t(time)) { perform_enqueued_jobs { Coming.new(now: Time.current).call } }
  end

  def words(message) = [ message.kind, message.title, message.body, message.address, message.alarm, message.channel ]

  # The moment of a lesson's reminder, for a window of hours (or a time the night before).
  def moment(starts_at, hours: 24, minute: nil)
    Coming.moment(CancellationWindow.closes_at(t(starts_at), hours: hours, night_before_minute: minute))
  end

  test "a lesson with no place says that none is agreed yet" do
    booked = lesson
    booked.update_columns(location_name: nil)
    assert_equal "Your lesson with Daniel is on Sat 19 Dec, 9:00 am. No place agreed yet. If you can't make it, cancel in the app by " \
                 "Fri 18 Dec, 9:00 am.", Coming.message(booked, marcus).body
  end

  test "a day before free cancelling ends: 2 days before a lesson with a 24-hour window" do
    assert_equal t("2026-12-17 09:00"), moment("2026-12-19 09:00")
    assert_equal t("2026-12-16 09:00"), moment("2026-12-19 09:00", hours: 48)
    assert_equal t("2026-12-15 09:00"), moment("2026-12-19 09:00", hours: 72)
  end

  test "a window that closes the night before: a day before 8 pm and 9 pm, and 10 pm goes at 8 pm" do
    assert_equal t("2026-12-17 20:00"), moment("2026-12-19 09:00", minute: 20 * 60)
    assert_equal t("2026-12-17 21:00"), moment("2026-12-19 09:00", minute: 21 * 60)
    assert_equal t("2026-12-17 20:00"), moment("2026-12-19 09:00", minute: 22 * 60)
  end

  test "a moment between 10 pm and 8 am goes at 8 pm the evening that night starts" do
    assert_equal t("2026-12-16 20:00"), moment("2026-12-19 07:59")
    assert_equal t("2026-12-17 08:00"), moment("2026-12-19 08:00")
    assert_equal t("2026-12-17 21:59"), moment("2026-12-19 21:59")
    assert_equal t("2026-12-17 20:00"), moment("2026-12-19 22:00")
    assert_equal t("2026-12-17 20:00"), moment("2026-12-19 23:30")
    assert_equal t("2026-12-17 20:00"), moment("2026-12-19 23:59")
    assert_equal t("2026-12-16 20:00"), moment("2026-12-19 00:00")
  end

  test "short windows: the moment can be past when the lesson is booked, and then there is none" do
    assert_equal t("2026-12-17 20:00"), moment("2026-12-19 09:00", hours: 2)
    assert_equal t("2026-12-17 20:00"), moment("2026-12-19 09:00", hours: 4)
    assert_equal t("2026-12-18 13:00"), moment("2026-12-19 15:00", hours: 2)

    closes_at = t("2026-12-19 13:00")
    assert_equal t("2026-12-18 13:00"), Coming.goes_at(closes_at, booked_at: t("2026-12-18 12:00"), now: t("2026-12-18 12:00"))
    assert_nil Coming.goes_at(closes_at, booked_at: t("2026-12-18 13:01"), now: t("2026-12-18 13:01"))
    assert_equal t("2026-12-18 13:00"), Coming.goes_at(closes_at, booked_at: t("2026-12-18 13:00"), now: t("2026-12-18 13:00")),
                 "booked at the moment itself still gets it"
  end

  test "a missed reminder goes at once, waits for 8 am at night, and goes no more once free cancelling ends" do
    closes_at = t("2026-12-19 07:00")
    assert_equal t("2026-12-17 20:00"), Coming.goes_at(closes_at, booked_at: nil, now: t("2026-12-17 12:00"))
    assert_equal t("2026-12-17 21:30"), Coming.goes_at(closes_at, booked_at: nil, now: t("2026-12-17 21:30"))
    assert_equal t("2026-12-18 08:00"), Coming.goes_at(closes_at, booked_at: nil, now: t("2026-12-17 22:00"))
    assert_equal t("2026-12-18 08:00"), Coming.goes_at(closes_at, booked_at: nil, now: t("2026-12-18 03:00"))
    assert_nil Coming.goes_at(closes_at, booked_at: nil, now: t("2026-12-19 07:00"))
    assert_nil Coming.goes_at(t("2026-12-18 07:30"), booked_at: nil, now: t("2026-12-17 22:30")), "8 am comes after free cancelling ends"
  end

  test "at its moment, one ordinary notice to the student, in the spec's words, and only once" do
    phone = give_phone(marcus)
    booked = lesson

    with_push do |fake|
      run_at("2026-12-17 08:59")
      assert_empty fake.sent

      run_at("2026-12-17 09:00")
      assert_equal [ phone.id ], fake.sent.map { _1.first.id }
      assert_equal [ "lesson_reminder", "Lesson reminder",
                     "Your lesson with Daniel is on Sat 19 Dec, 9:00 am. If you can't make it, cancel in the app by Fri 18 Dec, 9:00 am.",
                     "/my/lessons/#{booked.id}", false, "reminders" ], words(fake.sent.sole.last)
      assert_equal booked.starts_at, fake.sent.sole.last.expires_at, "a phone that was off isn't told of a lesson that has begun"
      assert_equal [ [ "lesson_reminder", false, "sent" ] ], PushMessage.where(user: marcus).pluck(:kind, :alarm, :outcome)

      run_at("2026-12-17 09:01")
      run_at("2026-12-18 08:00")
      assert_equal 1, fake.sent.size
    end
  end

  test "once reminded, later runs that day drop the lesson before reading its history" do
    give_phone(marcus)
    lesson
    run_at("2026-12-17 09:00")

    queries = []
    count = ->(*, payload) { queries << payload[:sql] }
    ActiveSupport::Notifications.subscribed(count, "sql.active_record") { run_at("2026-12-17 09:01") }

    assert queries.grep(/"reminders"/).any?
    assert_empty queries.grep(/"lesson_events"/)
  end

  test "runs a few seconds past the minute send it at its minute, once" do
    give_phone(marcus)
    lesson

    with_push do |fake|
      sent = %w[08:59:07 09:00:07 09:01:07 09:30:07].map do |at|
        run_at("2026-12-17 #{at}")
        fake.sent.size
      end

      assert_equal [ 0, 1, 1, 1 ], sent
    end
  end

  test "a lesson booked after its moment gets none" do
    give_phone(marcus)
    lesson(made_at: "2026-12-17 09:01")
    lesson(starts_at: "2026-12-19 15:00", hours: 2, made_at: "2026-12-18 14:00")

    with_push do |fake|
      %w[2026-12-17 09:02 2026-12-17 20:00 2026-12-18 14:01 2026-12-18 20:00].each_slice(2) { run_at(_1.join(" ")) }

      assert_empty fake.sent
    end
  end

  test "a short window booked in time is reminded at 8 pm the evening before, naming when free cancelling ends" do
    give_phone(marcus)
    lesson(hours: 2)

    with_push do |fake|
      run_at("2026-12-17 19:59")
      run_at("2026-12-17 20:00")

      assert_equal "Your lesson with Daniel is on Sat 19 Dec, 9:00 am. If you can't make it, cancel in the app by Sat 19 Dec, 7:00 am.",
                   fake.sent.sole.last.body
    end
  end

  test "a lesson confirmed late counts from when it was accepted, not from when it was asked for" do
    give_phone(marcus)
    asked = travel_to(t("2026-12-14 10:00")) do
      Lesson.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: learners(:marcus), payer: marcus,
                     starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"), location_name: "Kallang Tennis Centre",
                     status: "waiting_for_coach", created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24)
    end
    travel_to(t("2026-12-17 10:00")) { asked.update!(status: "confirmed") }

    with_push do |fake|
      run_at("2026-12-17 10:01")
      assert_empty fake.sent
    end
  end

  test "a lesson cancelled before its moment gets none, and one cancelled before the push goes sends nothing" do
    give_phone(marcus)
    early = lesson
    late = lesson(starts_at: "2026-12-19 10:00")
    travel_to(t("2026-12-16 12:00")) { early.update!(status: "cancelled") }

    with_push do |fake|
      travel_to(t("2026-12-17 09:00")) { Coming.new(now: Time.current).call }
      assert_enqueued_jobs 0, only: ScheduledPushJob

      travel_to(t("2026-12-17 10:00")) { Coming.new(now: Time.current).call }
      assert_enqueued_jobs 1, only: ScheduledPushJob
      travel_to(t("2026-12-17 10:00:30")) { late.update!(status: "cancelled") }
      travel_to(t("2026-12-17 10:01")) { perform_enqueued_jobs(only: ScheduledPushJob) }

      assert_empty fake.sent
      assert_equal 0, PushMessage.count
    end
  end

  test "a lesson moved before the push goes sends nothing then, and is reminded for its new time" do
    give_phone(marcus)
    booked = lesson

    with_push do |fake|
      travel_to(t("2026-12-17 09:00")) { Coming.new(now: Time.current).call }
      travel_to(t("2026-12-17 09:00:30")) { booked.move_to!(t("2026-12-20 09:00"), t("2026-12-20 10:00")) }
      travel_to(t("2026-12-17 09:01")) { perform_enqueued_jobs(only: ScheduledPushJob) }
      assert_empty fake.sent

      run_at("2026-12-18 08:59")
      run_at("2026-12-18 09:00")
      assert_equal "Your lesson with Daniel is on Sun 20 Dec, 9:00 am. If you can't make it, cancel in the app by Sat 19 Dec, 9:00 am.",
                   fake.sent.sole.last.body
    end
  end

  test "a reminded lesson moved later is reminded again for its new time; moved after its new moment, it isn't" do
    give_phone(marcus)
    later = lesson
    sooner = lesson(starts_at: "2026-12-19 15:00")
    # Daniel moves one to Tue 22 Dec (its new moment, Sun 20 Dec at 9:00 am, is ahead) and the other to
    # Sat 19 Dec at noon (its new moment, Thu 17 Dec at noon, has passed).

    with_push do |fake|
      run_at("2026-12-17 09:00")
      run_at("2026-12-17 15:00")
      assert_equal 2, fake.sent.size

      travel_to(t("2026-12-17 16:00")) do
        later.move_to!(t("2026-12-22 09:00"), t("2026-12-22 10:00"))
        sooner.move_to!(t("2026-12-19 12:00"), t("2026-12-19 13:00"))
      end
      run_at("2026-12-17 16:01")
      run_at("2026-12-20 09:00")

      assert_equal 3, fake.sent.size
      assert_match "Tue 22 Dec, 9:00 am", fake.sent.last.last.body
    end
  end

  test "a child's lesson goes to each parent, in a parent's words" do
    tom = users(:james_wong)
    [ lisa, tom ].each { GuardianLink.create!(parent: _1, learner: learners(:chloe)) }
    phones = [ give_phone(lisa), give_phone(tom) ]
    booked = lesson(starts_at: "2026-12-21 17:00", learner: learners(:chloe), payer: lisa)

    with_push do |fake|
      run_at("2026-12-19 17:00")

      assert_equal phones.map(&:id).sort, fake.sent.map { _1.first.id }.sort
      assert_equal [ [ "lesson_reminder", "Lesson reminder",
                       "Chloe's lesson with Daniel is on Mon 21 Dec, 5:00 pm. If Chloe can't make it, cancel in the app by Sun 20 Dec, 5:00 pm.",
                       "/my/lessons/#{booked.id}", false, "reminders" ] ], fake.sent.map { words(_1.last) }.uniq
      assert_equal 2, Reminder.where(kind: Coming::LESSON, record_id: booked.id).count
    end
  end

  test "a second parent added after the reminder went is reminded at the next run" do
    tom = users(:james_wong)
    GuardianLink.create!(parent: lisa, learner: learners(:chloe))
    give_phone(lisa)
    give_phone(tom)
    lesson(starts_at: "2026-12-21 17:00", learner: learners(:chloe), payer: lisa)

    with_push do |fake|
      run_at("2026-12-19 17:00")
      assert_equal [ lisa.id ], fake.sent.map { _1.first.user_id }

      GuardianLink.create!(parent: tom, learner: learners(:chloe))
      run_at("2026-12-19 17:01")
      assert_equal [ lisa.id, tom.id ], fake.sent.map { _1.first.user_id }
    end
  end

  test "a group class place reminds whoever can cancel it, with the class's words" do
    GuardianLink.create!(parent: lisa, learner: learners(:chloe))
    give_phone(lisa)
    give_phone(marcus)
    group_class, places = travel_to(t("2026-12-14 10:00")) do
      made = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), title: "Beginners' clinic",
                                starts_at: t("2026-12-22 09:00"), ends_at: t("2026-12-22 10:30"), location_name: "Kallang Tennis Centre",
                                capacity: 4, min_students: 2, rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
      [ made, [ [ learners(:chloe), lisa ], [ learners(:marcus), marcus ] ].map { GroupClassPlace.create!(group_class: made, learner: _1, payer: _2) } ]
    end

    with_push do |fake|
      run_at("2026-12-20 08:59")
      run_at("2026-12-20 09:00")

      by_user = fake.sent.to_h { [ _1.first.user_id, _1.last ] }
      assert_equal [ "lesson_reminder", "Class reminder",
                     "Beginners' clinic with Daniel is on Tue 22 Dec, 9:00 am. If Chloe can't make it, cancel Chloe's place in the app by Mon 21 Dec, 9:00 am.",
                     "/my/classes/#{group_class.id}", false, "reminders" ], words(by_user.fetch(lisa.id))
      assert_equal "Beginners' clinic with Daniel is on Tue 22 Dec, 9:00 am. If you can't make it, cancel your place in the app by Mon 21 Dec, 9:00 am.",
                   by_user.fetch(marcus.id).body
      assert_equal [ group_class.starts_at ], by_user.values.map(&:expires_at).uniq
      assert_equal places.map(&:id).sort, Reminder.where(kind: Coming::PLACE).pluck(:record_id).sort

      run_at("2026-12-20 09:01")
      assert_equal 2, fake.sent.size
    end
  end

  test "a place given up, a class cancelled, or a place taken after the moment gets none" do
    give_phone(marcus)
    give_phone(lisa)
    classes = travel_to(t("2026-12-14 10:00")) do
      [ "2026-12-22 09:00", "2026-12-22 11:00", "2026-12-22 13:00" ].map do |at|
        GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), starts_at: t(at), ends_at: t(at) + 90.minutes,
                           location_name: "Kallang Tennis Centre", capacity: 4, min_students: 1,
                           rates: { "1" => 8000, "2" => 6000, "3" => 5000, "4" => 5500 })
      end
    end
    given_up, cancelled = travel_to(t("2026-12-14 10:00")) do
      classes.first(2).map { GroupClassPlace.create!(group_class: _1, learner: learners(:marcus), payer: marcus) }
    end
    travel_to(t("2026-12-16 10:00")) do
      given_up.update!(status: "cancelled", cancelled_at: Time.current)
      cancelled.group_class.update!(status: "cancelled", cancelled_reason: "coach", cancelled_at: Time.current)
    end
    travel_to(t("2026-12-20 13:01")) { GroupClassPlace.create!(group_class: classes.last, learner: learners(:chloe), payer: lisa) }

    with_push do |fake|
      %w[09:00 11:00 13:02].each { run_at("2026-12-20 #{_1}") }

      assert_empty fake.sent
    end
  end

  test "after a sleep the reminder is made up at the next run, but waits through the night for 8 am" do
    give_phone(marcus)
    daytime = lesson
    night = lesson(hours: 2)

    with_push do |fake|
      run_at("2026-12-17 13:00")
      assert_equal [ daytime.id ], fake.sent.map { _1.last.address.split("/").last }

      # Asleep from before 8 pm: the 8 pm reminder waits for 8 am, as free cancelling lasts until 7:00 am on Saturday.
      run_at("2026-12-17 23:00")
      run_at("2026-12-18 07:59")
      assert_equal 1, fake.sent.size
      run_at("2026-12-18 08:00")
      assert_equal [ daytime.id, night.id ], fake.sent.map { _1.last.address.split("/").last }
    end
  end

  test "a reminder missed until free cancelling ended is never sent" do
    give_phone(marcus)
    lesson

    with_push do |fake|
      run_at("2026-12-18 09:00")
      run_at("2026-12-18 12:00")

      assert_empty fake.sent
      assert_not Reminder.exists?(user: marcus)
    end
  end

  test "two runs at once send once" do
    give_phone(marcus)
    lesson

    with_push do |fake|
      travel_to(t("2026-12-17 09:00")) do
        first = Coming.new(now: Time.current)
        read = first.plan
        perform_enqueued_jobs { Coming.new(now: Time.current).call }
        assert_equal 1, fake.sent.size

        assert_empty perform_enqueued_jobs { first.deliver(read) }
      end
      assert_equal 1, fake.sent.size
      assert_equal 1, Reminder.where(user: marcus).count
    end
  end

  test "the push carries only ids through the job queue" do
    phone = give_phone(marcus)
    booked = lesson
    travel_to(t("2026-12-17 09:00")) { Coming.new(now: Time.current).call }

    job = enqueued_jobs.find { _1[:job] == ScheduledPushJob }
    assert_equal [ marcus.id, phone.id, Coming::LESSON, booked.id ], ActiveJob::Arguments.deserialize(job[:args])
    assert_no_match(/Marcus|Daniel/, job[:args].to_json)
  end

  test "a fault with one reminder holds up nobody else's, and doesn't use it up" do
    give_phone(marcus)
    give_phone(lisa)
    lesson
    lesson(learner: learners(:chloe), payer: lisa, starts_at: "2026-12-19 09:00")
    message = Coming.method(:message)
    failing = ->(record, user) { user.id == lisa.id ? raise(ArgumentError) : message.call(record, user) }

    with_push do |fake|
      reports = Coming.stub(:message, failing) { capture_error_reports(ArgumentError) { run_at("2026-12-17 09:00") } }
      assert_equal [ "User #{lisa.id}" ], reports.map { _1.context[:no_lesson_reminder] }, "staff hear of it"
      assert_equal [ marcus.id ], fake.sent.map { _1.first.user_id }
      assert_not Reminder.exists?(user: lisa)

      run_at("2026-12-17 09:01")
      assert_equal [ marcus.id, lisa.id ], fake.sent.map { _1.first.user_id }
    end
  end

  test "a payer switched off before the push goes is sent nothing" do
    give_phone(marcus)
    lesson
    travel_to(t("2026-12-17 09:00")) { Coming.new(now: Time.current).call }
    assert_enqueued_jobs 1, only: ScheduledPushJob
    marcus.update_columns(switched_off_at: t("2026-12-17 09:00:30"))

    with_push do |fake|
      travel_to(t("2026-12-17 09:01")) { perform_enqueued_jobs(only: ScheduledPushJob) }

      assert_empty fake.sent
      assert_equal 0, PushMessage.count
    end
  end

  test "while the coach's account is switched off, nobody is reminded of their lessons" do
    give_phone(marcus)
    give_phone(lisa)
    lesson
    lesson(learner: learners(:chloe), payer: lisa)
    users(:daniel).update_columns(switched_off_at: t("2026-12-16 12:00"))

    with_push do |fake|
      run_at("2026-12-17 09:00")

      assert_empty fake.sent
      assert_equal 0, PushMessage.count
    end
  end

  test "nothing during the v1 import" do
    give_phone(marcus)
    lesson

    with_push do |fake|
      Import::V1::Quiet.during { run_at("2026-12-17 09:00") }

      assert_empty fake.sent
      assert_equal 0, Reminder.count
    end
  end
end
