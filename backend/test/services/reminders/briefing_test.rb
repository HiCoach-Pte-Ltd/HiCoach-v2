require "test_helper"

# The coach's daily briefing (slice 8, piece 7): at 8 pm, an alarm to each coach with a confirmed lesson
# or group class tomorrow. Push::Fake stands in for Firebase. On Mon 14 Dec Daniel has one lesson in the
# fixtures, Ravi Nair's at 7:00 pm; nothing on Fri 18 Dec.
class RemindersBriefingTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  Briefing = Reminders::Briefing

  def daniel = users(:daniel)
  def coach = coach_profiles(:daniel)

  def run_at(time)
    travel_to(t(time)) { perform_enqueued_jobs { Briefing.new(now: Time.current).call } }
  end

  def words(message) = [ message.kind, message.title, message.body, message.address, message.alarm, message.channel ]

  def lesson(starts_at, status: "confirmed", learner: learners(:priya), payer: users(:priya))
    travel_to(t("2026-12-10 10:00")) do
      Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: learner, payer: payer, starts_at: t(starts_at),
                     ends_at: t(starts_at) + 1.hour, location_name: "Kallang Tennis Centre", status: status,
                     created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24)
    end
  end

  # A class on Mon 14 Dec needing min_students, with students in it.
  def group_class(starts_at, min_students: 2, students: 2, title: "Beginners' clinic", made_at: "2026-12-10 10:00")
    travel_to(t(made_at)) do
      made = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), title: title, starts_at: t(starts_at),
                                ends_at: t(starts_at) + 90.minutes, location_name: "Farrer Park Tennis Centre", capacity: 4,
                                min_students: min_students, rates: { "1" => 8000, "2" => 6000, "3" => 5000, "4" => 5500 })
      %i[marcus alex priya].first(students).each { GroupClassPlace.create!(group_class: made, learner: learners(_1), payer: users(_1)) }
      made
    end
  end

  # Ravi Nair's at 7:00 pm is the fixtures' only lesson that Monday.
  test "a lesson with no place agreed yet is said" do
    monday = Date.new(2026, 12, 14)
    said = -> { Briefing.message(coach, monday, now: t("2026-12-13 20:00")).body }
    ravi = Briefing.items(coach, monday).sole.record
    ravi.update_columns(location_name: nil, location_detail: nil)
    assert_equal "Tomorrow: 1 lesson, at 7:00 pm. No place agreed yet.", said.call

    early = lesson("2026-12-14 07:00")
    assert_equal "Tomorrow: 2 lessons, the first at 7:00 am. No place agreed yet for the 7:00 pm lesson.", said.call
    early.update_columns(location_name: nil)
    assert_equal "Tomorrow: 2 lessons, the first at 7:00 am. No place agreed yet for 2 lessons.", said.call
  end

  test "at 8 pm, one alarm to the coach with tomorrow's count and first time, and only once" do
    phone = give_phone(daniel)

    with_push do |fake|
      run_at("2026-12-13 19:59")
      assert_empty fake.sent

      run_at("2026-12-13 20:00")
      assert_equal [ phone.id ], fake.sent.map { _1.first.id }
      assert_equal [ "briefing", "Daily briefing", "Tomorrow: 1 lesson, at 7:00 pm", "/briefing?date=2026-12-14", true, "reminders" ],
                   words(fake.sent.sole.last)
      assert_equal t("2026-12-14 00:00"), fake.sent.sole.last.expires_at, "after midnight it isn't tomorrow any more"
      assert_equal [ [ "briefing", true, "sent" ] ], PushMessage.where(user: daniel).pluck(:kind, :alarm, :outcome)

      run_at("2026-12-13 20:01")
      run_at("2026-12-13 21:30")
      assert_equal 1, fake.sent.size
    end
  end

  test "runs a few seconds past the minute send it at 8 pm, once" do
    give_phone(daniel)

    with_push do |fake|
      sent = %w[19:59:07 20:00:07 20:01:07].map do |at|
        run_at("2026-12-13 #{at}")
        fake.sent.size
      end

      assert_equal [ 0, 1, 1 ], sent
    end
  end

  test "a briefing whose words fail is reported to staff, and isn't used up" do
    give_phone(daniel)

    with_push do |fake|
      reports = Reminders::Briefing.stub(:message, ->(*, **) { raise ArgumentError }) { capture_error_reports(ArgumentError) { run_at("2026-12-13 20:00") } }
      assert_includes reports.map { _1.context[:not_briefed] }, "CoachProfile #{coach.id}"
      run_at("2026-12-13 20:01")
      assert_equal 1, fake.sent.size
    end
  end

  test "lessons and group classes are counted apart, and the first is whichever starts first" do
    give_phone(daniel)
    lesson("2026-12-14 09:00")
    group_class("2026-12-14 07:00")
    group_class("2026-12-14 11:00", students: 1, title: "Not running").update!(night_checked_at: t("2026-12-13 20:00"))

    with_push do |fake|
      run_at("2026-12-13 20:00")

      assert_equal "Tomorrow: 2 lessons and 2 group classes, the first at 7:00 am", fake.sent.sole.last.body
    end
  end

  test "a class its 8 pm check is about to cancel isn't counted, nor a cancelled lesson or one still waiting" do
    give_phone(daniel)
    group_class("2026-12-14 07:00", students: 1)
    group_class("2026-12-14 08:00", min_students: 1, students: 0)
    lesson("2026-12-14 06:00", status: "cancelled")
    lesson("2026-12-14 06:30", status: "waiting_for_coach")

    with_push do |fake|
      run_at("2026-12-13 20:00")

      assert_equal "Tomorrow: 1 lesson, at 7:00 pm", fake.sent.sole.last.body
    end
  end

  test "a class made after 8 pm for tomorrow counts with too few students, because no check will cancel it" do
    give_phone(daniel)
    group_class("2026-12-14 07:00", students: 1, made_at: "2026-12-13 20:10")

    with_push do |fake|
      run_at("2026-12-13 20:15")

      assert_equal "Tomorrow: 1 lesson and 1 group class, the first at 7:00 am", fake.sent.sole.last.body
    end
  end

  test "a coach with nothing tomorrow gets none, nor one whose lessons tomorrow are all cancelled" do
    give_phone(daniel)
    lessons(:ravi_nair_dec_14).update!(status: "cancelled")

    with_push do |fake|
      run_at("2026-12-13 20:00")
      run_at("2026-12-17 20:00")

      assert_empty fake.sent
      assert_not Reminder.exists?(user: daniel)
    end
  end

  test "a lesson cancelled before the push goes leaves nothing to send" do
    give_phone(daniel)
    travel_to(t("2026-12-13 20:00")) { Briefing.new(now: Time.current).call }
    assert_enqueued_jobs 1, only: ScheduledPushJob
    lessons(:ravi_nair_dec_14).update!(status: "cancelled")

    with_push do |fake|
      travel_to(t("2026-12-13 20:01")) { perform_enqueued_jobs(only: ScheduledPushJob) }

      assert_empty fake.sent
    end
  end

  test "after a sleep it is made up until 10 pm, and not after" do
    give_phone(daniel)

    with_push do |fake|
      run_at("2026-12-13 21:59")
      assert_equal 1, fake.sent.size
    end

    Reminder.delete_all
    with_push do |fake|
      run_at("2026-12-13 22:00")
      run_at("2026-12-14 07:00")
      run_at("2026-12-14 19:59")
      assert_empty fake.sent
    end
  end

  test "a coach with nothing at 8 pm who gets a lesson for tomorrow at 9:30 pm is briefed then" do
    give_phone(daniel)

    with_push do |fake|
      run_at("2026-12-17 20:00")
      assert_empty fake.sent

      lesson("2026-12-18 10:00")
      run_at("2026-12-17 21:30")
      assert_equal [ "Tomorrow: 1 lesson, at 10:00 am" ], fake.sent.map { _1.last.body }
    end
  end

  test "a switched-off coach gets none, nor one switched off before the push goes" do
    give_phone(daniel)
    daniel.update_columns(switched_off_at: t("2026-12-13 12:00"))

    with_push do |fake|
      run_at("2026-12-13 20:00")
      assert_empty fake.sent
      assert_not Reminder.exists?(user: daniel)

      daniel.update_columns(switched_off_at: nil)
      travel_to(t("2026-12-16 20:00")) { Briefing.new(now: Time.current).call }
      assert_enqueued_jobs 1, only: ScheduledPushJob
      daniel.update_columns(switched_off_at: t("2026-12-16 20:00:30"))
      travel_to(t("2026-12-16 20:01")) { perform_enqueued_jobs(only: ScheduledPushJob) }
      assert_empty fake.sent
    end
  end

  test "once each evening: the next evening briefs again for the day after" do
    give_phone(daniel)

    with_push do |fake|
      run_at("2026-12-13 20:00")
      run_at("2026-12-16 20:00")

      assert_equal [ "Tomorrow: 1 lesson, at 7:00 pm", "Tomorrow: 1 lesson, at 6:00 pm" ], fake.sent.map { _1.last.body }
      assert_equal [ "/briefing?date=2026-12-14", "/briefing?date=2026-12-17" ], fake.sent.map { _1.last.address }
      assert_equal 1, Reminder.where(user: daniel).count
    end
  end

  test "two runs at once send once" do
    give_phone(daniel)

    with_push do |fake|
      travel_to(t("2026-12-13 20:00")) do
        first = Briefing.new(now: Time.current)
        read = first.plan
        perform_enqueued_jobs { Briefing.new(now: Time.current).call }
        assert_equal 1, fake.sent.size

        assert_empty perform_enqueued_jobs { first.deliver(read) }
      end
      assert_equal 1, fake.sent.size
    end
  end

  test "a coach who turned the briefing off gets none" do
    give_phone(daniel)
    coach.update!(daily_briefing: false)

    with_push do |fake|
      run_at("2026-12-13 20:00")

      assert_empty fake.sent
    end
  end

  test "each coach gets their own" do
    give_phone(daniel)
    give_phone(users(:other_coach))

    with_push do |fake|
      run_at("2026-12-13 20:00")

      assert_equal({ daniel.id => "Tomorrow: 1 lesson, at 7:00 pm", users(:other_coach).id => "Tomorrow: 1 lesson, at 10:00 am" },
                   fake.sent.to_h { [ _1.first.user_id, _1.last.body ] })
    end
  end

  test "the line names the day and counts what is on it" do
    now = t("2026-12-13 20:00")
    lesson("2026-12-14 07:00")
    lesson("2026-12-14 08:00")
    lesson("2026-12-14 09:00")

    assert_equal "Tomorrow: 4 lessons, the first at 7:00 am", Briefing.line(Briefing.items(coach, Date.new(2026, 12, 14)), Date.new(2026, 12, 14), now: now)
    assert_equal "Today: nothing booked", Briefing.line([], Date.new(2026, 12, 13), now: now)
    assert_equal "Thu 17 Dec: 1 lesson, at 6:00 pm", Briefing.line(Briefing.items(coach, Date.new(2026, 12, 17)), Date.new(2026, 12, 17), now: now)
  end

  test "nothing during the v1 import" do
    give_phone(daniel)

    with_push do |fake|
      Import::V1::Quiet.during { run_at("2026-12-13 20:00") }

      assert_empty fake.sent
      assert_equal 0, Reminder.count
    end
  end
end
