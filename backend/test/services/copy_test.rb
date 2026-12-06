require "test_helper"

class CopyTest < ActiveSupport::TestCase
  test "copy formats" do
    assert_equal [ "S$80", "S$96.50", "S$1,486" ], [ Copy.money(8000), Copy.money(9650), Copy.money(148_600) ]
    assert_equal [ "1 credit", "0.75 credit", "1.5 credits" ], [ Copy.credits(60), Copy.credits(45), Copy.credits(90) ]
    assert_equal [ "5 min", "35 min", "1 h", "1 h 15 min", "1 h 30 min" ], [ 5, 35, 60, 75, 90 ].map { Copy.duration(_1) }
    assert_equal "Thu 31 Dec", Copy.day(Date.new(2026, 12, 31))
  end

  test "more money and credit formats" do
    assert_equal [ "S$1.04", "S$0", "S$12,345.67" ], [ Copy.money(104), Copy.money(0), Copy.money(1_234_567) ]
    assert_equal [ "2 credits", "0.5 credit" ], [ Copy.credits(120), Copy.credits(30) ]
    assert_equal [ "1 credit hour", "1.5 credit hours", "2 credit hours" ], [ Copy.credit_hours(60), Copy.credit_hours(90), Copy.credit_hours(120) ]
    assert_equal "2 h", Copy.duration(120)
  end

  test "times and days are Singapore time" do
    utc = Time.utc(2026, 12, 12, 1, 20) # 9:20 am in Singapore
    assert_equal [ "9:20 am", "Sat 12 Dec", "Sat 12 Dec, 9:20 am" ], [ Copy.time(utc), Copy.day(utc), Copy.day_time(utc) ]
    assert_equal "Sat 12 Dec, 11:00 am", Copy.day_time(t("2026-12-12 11:00"))
    assert_equal "12:15 am", Copy.time(t("2026-12-28 00:15"))
    assert_equal "Sun 13 Dec", Copy.day(Time.utc(2026, 12, 12, 16, 30))
    assert_equal "Sun 13 Dec", Copy.day(DateTime.new(2026, 12, 12, 16, 30)) # 12:30 am on Sunday in Singapore
  end

  test "weekdays run 1 (Monday) to 7 (Sunday)" do
    assert_equal [ "Mondays", "Saturdays", "Sundays" ], [ 1, 6, 7 ].map { Copy.weekday_plural(_1) }
    assert_equal [ "Mon", "Sat", "Sun" ], [ 1, 6, 7 ].map { Copy.weekday_short(_1) }
  end

  test "first names" do
    assert_equal [ "Priya", "Chloe" ], [ Copy.first_name("Priya Lim"), Copy.first_name("Chloe") ]
  end

  test "the calendar line for one lesson" do
    assert_equal "The lesson leaves your Google Calendar and Priya's.", Copy.calendar_line(coach_connected: true, students: [ "Priya" ])
    assert_equal "The lesson leaves your Google Calendar.", Copy.calendar_line(coach_connected: true, students: [])
    assert_equal "The lesson leaves Priya's Google Calendar.", Copy.calendar_line(coach_connected: false, students: [ "Priya" ])
    assert_nil Copy.calendar_line(coach_connected: false, students: [])
  end

  test "the calendar line for several lessons" do
    assert_equal "The lessons leave your Google Calendar and your students'.", Copy.calendar_line(coach_connected: true, students: [ "Priya" ], plural: true)
    assert_equal "The lessons leave your Google Calendar.", Copy.calendar_line(coach_connected: true, students: [], plural: true)
    assert_equal "The lessons leave your students' Google Calendars.", Copy.calendar_line(coach_connected: false, students: [ "Priya", "Lisa" ], plural: true)
    assert_nil Copy.calendar_line(coach_connected: false, students: [], plural: true)
  end

  test "refusal messages are worded here" do
    assert_equal "That isn't a reason a lesson can be cancelled for.", Copy.refusal("invalid_reason")
    assert_equal "That lesson isn't in your schedule.", Copy.refusal("not_found")
    assert_raises(KeyError) { Copy.refusal("no_such_code") }
  end

  test "a verb agrees with an amount of credit" do
    assert_equal [ "is", "is", "are", "are" ], [ 45, 60, 90, 120 ].map { Copy.credit_verb(_1, "is", "are") }
    assert_equal "go", Copy.credit_verb(90, "goes", "go")
  end
end
