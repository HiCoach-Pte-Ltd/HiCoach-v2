require "test_helper"

# When a reminder about a thing waiting on an answer is due (slice 8, piece 6; spec, "Notifications
# (Decided)" and "Slice 8's choices"). Schedule is a pure function, so each boundary is asked directly.
class RemindersScheduleTest < ActiveSupport::TestCase
  Record = Struct.new(:id)

  # A booking for Tue 15 Dec, 6:00 pm unless said otherwise.
  def thing(kind: "booking", made: "2026-12-14 09:00", lesson: "2026-12-15 18:00", stop: nil)
    lesson_at = lesson && t(lesson)
    Reminders::Thing.new(kind: kind, record: Record.new("r1"), user_id: "u1", made_at: t(made), lesson_at: lesson_at,
                         stop_at: stop ? t(stop) : lesson_at)
  end

  def due?(thing, now, last: nil) = Reminders::Schedule.due?(thing, last_at: last && sg(last), now: sg(now))
  def next_at(thing, now, last: nil) = Reminders::Schedule.next_at(thing, last_at: last && sg(last), now: sg(now))
  def sg(value) = value.is_a?(String) ? t(value) : value

  test "every 4 hours from the request, between 8 am and 10 pm: a moment before 8 am waits until 8 am" do
    early = thing(made: "2026-12-14 03:59", lesson: "2026-12-19 18:00")

    assert_not due?(early, "2026-12-14 07:59")
    assert_equal t("2026-12-14 08:00"), next_at(early, "2026-12-14 07:59")
    assert due?(early, "2026-12-14 08:00")

    on_the_hour = thing(made: "2026-12-14 04:00", lesson: "2026-12-19 18:00")
    assert due?(on_the_hour, "2026-12-14 08:00")
    assert_not due?(on_the_hour, "2026-12-14 08:01", last: "2026-12-14 08:00")
    assert_equal t("2026-12-14 12:00"), next_at(on_the_hour, "2026-12-14 08:01", last: "2026-12-14 08:00")
  end

  test "every 4 hours for the first 3 days, then once a day at the hour it was made" do
    waiting = thing(made: "2026-12-14 09:00", lesson: "2026-12-24 18:00")

    assert_equal t("2026-12-16 21:00"), next_at(waiting, "2026-12-16 17:01", last: "2026-12-16 17:00")
    assert_equal t("2026-12-17 09:00"), next_at(waiting, "2026-12-17 08:01", last: "2026-12-17 08:00")
    assert_equal t("2026-12-18 09:00"), next_at(waiting, "2026-12-17 09:01", last: "2026-12-17 09:00")
    assert_not due?(waiting, "2026-12-17 13:00", last: "2026-12-17 09:00")
    assert_equal t("2026-12-23 18:00"), next_at(waiting, "2026-12-23 09:01", last: "2026-12-23 09:00"), "24 hours before still comes"
  end

  test "a moment at 10 pm exactly waits until 8 am; one a minute before goes" do
    at_ten = thing(made: "2026-12-14 18:00", lesson: "2026-12-19 18:00")
    assert_not due?(at_ten, "2026-12-14 22:00")
    assert_not due?(at_ten, "2026-12-15 07:59")
    assert_equal t("2026-12-15 08:00"), next_at(at_ten, "2026-12-14 22:00")
    assert due?(at_ten, "2026-12-15 08:00")

    before_ten = thing(made: "2026-12-14 17:59", lesson: "2026-12-19 18:00")
    assert due?(before_ten, "2026-12-14 21:59")
  end

  test "reminders exactly 24 hours and 3 hours before the lesson" do
    booking = thing(made: "2026-12-14 09:00", lesson: "2026-12-15 18:00")

    assert_not due?(booking, "2026-12-14 17:59", last: "2026-12-14 17:00")
    assert due?(booking, "2026-12-14 18:00", last: "2026-12-14 17:00")

    assert_not due?(booking, "2026-12-15 14:59", last: "2026-12-15 13:00")
    assert due?(booking, "2026-12-15 15:00", last: "2026-12-15 13:00")
  end

  test "every 30 minutes in the last 3 hours, through the night" do
    dawn = thing(made: "2026-12-14 09:00", lesson: "2026-12-16 06:00")

    assert_not due?(dawn, "2026-12-16 02:59", last: "2026-12-15 21:00")
    assert_equal t("2026-12-16 03:00"), next_at(dawn, "2026-12-15 22:30", last: "2026-12-15 21:00")
    %w[03:00 03:30 04:00 04:30 05:00 05:30].each_cons(2) do |at, following|
      sent = t("2026-12-16 #{at}")
      assert due?(dawn, sent, last: "2026-12-15 21:00"), at
      assert_not due?(dawn, sent + 29.minutes, last: sent), at
      assert_equal t("2026-12-16 #{following}"), next_at(dawn, sent, last: sent)
    end
    assert due?(dawn, "2026-12-16 05:30", last: "2026-12-16 05:00")
    assert_nil next_at(dawn, "2026-12-16 05:30", last: "2026-12-16 05:30"), "nothing once the lesson starts"
    assert_nil next_at(dawn, "2026-12-16 06:00")
  end

  test "no two reminders within 30 minutes: the first notice counts" do
    late = thing(made: "2026-12-15 15:10", lesson: "2026-12-15 18:00")

    assert_not due?(late, "2026-12-15 15:30")
    assert_equal t("2026-12-15 16:00"), next_at(late, "2026-12-15 15:30")
    assert due?(late, "2026-12-15 16:00")
  end

  test "a weather report every 10 minutes, at any hour, until the lesson ends" do
    report = thing(kind: "weather", made: "2026-12-15 17:00", lesson: "2026-12-15 18:00", stop: "2026-12-15 19:00")

    assert_not due?(report, "2026-12-15 17:09")
    assert due?(report, "2026-12-15 17:10")
    assert_not due?(report, "2026-12-15 17:19", last: "2026-12-15 17:10")
    assert due?(report, "2026-12-15 17:20", last: "2026-12-15 17:10")
    assert due?(report, "2026-12-15 18:50", last: "2026-12-15 18:40")
    assert_nil next_at(report, "2026-12-15 18:50", last: "2026-12-15 18:50"), "19:00 is the lesson's end"
    assert_nil next_at(report, "2026-12-15 19:00", last: "2026-12-15 18:50")

    night = thing(kind: "weather", made: "2026-12-16 04:40", lesson: "2026-12-16 06:00", stop: "2026-12-16 07:00")
    assert due?(night, "2026-12-16 04:50")
  end

  test "a no-show report has no lesson ahead: only the 4-hourly reminders, until its deadline" do
    afternoon = thing(kind: "no_show", made: "2026-12-15 14:00", lesson: nil, stop: "2026-12-16 00:00")
    assert due?(afternoon, "2026-12-15 18:00")
    assert_nil next_at(afternoon, "2026-12-15 18:00", last: "2026-12-15 18:00"), "22:00 waits for 8 am, after midnight"

    evening = thing(kind: "no_show", made: "2026-12-15 19:30", lesson: nil, stop: "2026-12-16 00:00")
    assert_nil next_at(evening, "2026-12-15 19:30")
  end

  test "a run missed while the server slept is made up at its next run" do
    booking = thing(made: "2026-12-14 09:00", lesson: "2026-12-19 18:00")

    assert due?(booking, "2026-12-14 17:20", last: "2026-12-14 13:00"), "the 5:00 pm reminder, 20 minutes late"
  end

  test "a sleep across several moments gives one reminder, and none once the lesson has started" do
    booking = thing(made: "2026-12-14 09:00", lesson: "2026-12-15 18:00")

    assert_equal t("2026-12-14 17:00"), Reminders::Schedule.due_moment(booking, last_at: t("2026-12-14 09:00"), now: t("2026-12-14 17:30"))
    assert_not due?(booking, "2026-12-14 17:31", last: "2026-12-14 17:00"), "1:00 pm isn't sent as well"
    assert_equal t("2026-12-14 18:00"), next_at(booking, "2026-12-14 17:31", last: "2026-12-14 17:00")

    assert_nil next_at(booking, "2026-12-15 18:05", last: "2026-12-15 17:00"), "the 5:30 pm one isn't made up after the start"
  end
end
