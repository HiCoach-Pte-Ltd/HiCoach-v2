require "test_helper"

class CopyTest < ActiveSupport::TestCase
  test "copy formats" do
    assert_equal [ "S$80", "S$96.50", "S$1,486" ], [ Copy.money(8000), Copy.money(9650), Copy.money(148_600) ]
    assert_equal [ "1 h of credit", "45 min of credit", "1 h 30 min of credit" ], [ Copy.credits(60), Copy.credits(45), Copy.credits(90) ]
    assert_equal [ "5 min", "35 min", "1 h", "1 h 15 min", "1 h 30 min" ], [ 5, 35, 60, 75, 90 ].map { Copy.duration(_1) }
    assert_equal "Thu 31 Dec", Copy.day(Date.new(2026, 12, 31))
    assert_equal [ "6:00 to 7:00 pm", "11:30 am to 12:30 pm", "9:15 to 9:45 am" ],
                 [ %w[18:00 19:00], %w[11:30 12:30], %w[09:15 09:45] ].map { |from, to| Copy.times(t("2026-12-16 #{from}"), t("2026-12-16 #{to}")) }
  end

  test "more money and credit formats" do
    assert_equal [ "S$1.04", "S$0", "S$12,345.67" ], [ Copy.money(104), Copy.money(0), Copy.money(1_234_567) ]
    assert_equal [ "2 h of credit", "30 min of credit", "5 min of credit" ], [ Copy.credits(120), Copy.credits(30), Copy.credits(5) ]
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

  test "a past day of an earlier year says its year, from midnight in Singapore on 1 January" do
    lesson = t("2026-12-31 18:00")
    assert_equal "Thu 31 Dec", Copy.past_day(lesson, t("2026-12-31 23:59"))
    assert_equal "Thu 31 Dec 2026", Copy.past_day(lesson, t("2027-01-01 00:00"))
    assert_equal "Fri 1 Jan", Copy.past_day(t("2027-01-01 00:30"), t("2026-12-31 23:59")), "a day to come needs no year"
  end

  test "weekdays run 1 (Monday) to 7 (Sunday)" do
    assert_equal [ "Mondays", "Saturdays", "Sundays" ], [ 1, 6, 7 ].map { Copy.weekday_plural(_1) }
    assert_equal [ "Mon", "Sat", "Sun" ], [ 1, 6, 7 ].map { Copy.weekday_short(_1) }
  end

  test "first names" do
    assert_equal [ "Priya", "Chloe" ], [ Copy.first_name("Priya Lim"), Copy.first_name("Chloe") ]
  end

  test "a comma after the first word is left out" do
    assert_equal [ "Tan", "Mrs Lee", nil ], [ "Tan, Wei Ming", "Mrs Lee, Hui Min", nil ].map { Copy.first_name(_1) }
    assert_equal({ "Tan, Wei Ming" => "Tan, Wei Ming", "Tan Jia Hao" => "Tan Jia Hao" }, Copy.line_names([ "Tan, Wei Ming", "Tan Jia Hao" ]))
  end

  # An older person's name is often typed the way they are called.
  test "a title keeps the name after it" do
    assert_equal [ "Mrs Lee", "mr. Ong", "Mdm Goh", "Mr", "Drew" ],
                 [ "Mrs Lee Hui Min", "mr. Ong", "Mdm Goh", "Mr", "Drew Tan" ].map { Copy.first_name(_1) }
    assert_equal({ "Mrs Lee" => "Mrs Lee", "Mrs Goh Siew Eng" => "Mrs Goh" }, Copy.line_names([ "Mrs Lee", "Mrs Goh Siew Eng" ]))
  end

  test "an emoji in front of a name is passed over" do
    assert_equal [ "Mia", "Coach Ben", "🎾", "陈伟明" ], [ "👧🏽 Mia", "🎾 Coach Ben", "🎾", "陈伟明" ].map { Copy.first_name(_1) }
  end

  test "an initial is a whole letter or a whole emoji, never half of one" do
    assert_equal [ "L", "M", "M", "陈", "மீ", "👨‍👩‍👧", "🇸🇬", "" ],
                 [ "Lisa", "👧🏽 Mia", "(Mum) Jo", "陈伟明", "மீனா", "👨‍👩‍👧", "🇸🇬", nil ].map { Copy.initial(_1) }
  end

  test "a lesson link's \"New student\" is the student, not someone called New" do
    assert_equal "the student", Copy.first_name("New student")
  end

  test "sentences start with a capital, and nothing else changes" do
    assert_equal "The student isn't charged. Nothing is taken from the card.",
                 Copy.sentences("the student isn't charged. Nothing is taken from the card.")
    assert_equal "Lisa is charged S$12.50. The student gets 1 h back.", Copy.sentences("Lisa is charged S$12.50. the student gets 1 h back.")
    assert_equal "If you call it off, the student isn't charged.", Copy.sentences("If you call it off, the student isn't charged.")
    assert_nil Copy.sentences(nil)
  end

  test "the calendar line for one lesson" do
    assert_equal "The lesson leaves your Google Calendar and Priya's.", Copy.calendar_line(coach_connected: true, students: [ "Priya" ], google: true)
    assert_equal "The lesson leaves your Google Calendar.", Copy.calendar_line(coach_connected: true, students: [], google: true)
    assert_equal "The lesson leaves Priya's Google Calendar.", Copy.calendar_line(coach_connected: false, students: [ "Priya" ], google: true)
    assert_nil Copy.calendar_line(coach_connected: false, students: [], google: true)
  end

  test "the calendar lines when an iPhone's calendar is among them say calendar" do
    assert_equal "The lesson leaves your calendar and Priya's.", Copy.calendar_line(coach_connected: true, students: [ "Priya" ], google: false)
    assert_equal "The lesson leaves Priya's calendar.", Copy.calendar_line(coach_connected: false, students: [ "Priya" ], google: false)
    assert_equal "The lessons leave your students' calendars.",
                 Copy.calendar_line(coach_connected: false, students: [ "Priya", "Lisa" ], plural: true, google: false)
    assert_equal "The lessons leave your calendar.", Copy.lessons_calendar_line(coach_connected: true, student: nil, google: false)
    assert_equal [ "Your Google Calendar is busy then.", "Your calendar is busy then." ], [ true, false ].map { Copy.calendar_busy(google: _1) }
  end

  test "the calendar line for several lessons" do
    assert_equal "The lessons leave your Google Calendar and your students'.", Copy.calendar_line(coach_connected: true, students: [ "Priya" ], plural: true, google: true)
    assert_equal "The lessons leave your Google Calendar.", Copy.calendar_line(coach_connected: true, students: [], plural: true, google: true)
    assert_equal "The lessons leave your students' Google Calendars.", Copy.calendar_line(coach_connected: false, students: [ "Priya", "Lisa" ], plural: true, google: true)
    assert_nil Copy.calendar_line(coach_connected: false, students: [], plural: true, google: true)
  end

  test "the calendar line for one student's lessons (a series cancelled from a lesson on)" do
    assert_equal "The lessons leave your Google Calendar and Lisa's.", Copy.lessons_calendar_line(coach_connected: true, student: "Lisa", google: true)
    assert_equal "The lessons leave your Google Calendar.", Copy.lessons_calendar_line(coach_connected: true, student: nil, google: true)
    assert_equal "The lessons leave Lisa's Google Calendar.", Copy.lessons_calendar_line(coach_connected: false, student: "Lisa", google: true)
    assert_nil Copy.lessons_calendar_line(coach_connected: false, student: nil, google: true)
  end

  test "refusal messages are worded here" do
    assert_equal "That isn't a reason a lesson can be cancelled for.", Copy.refusal("invalid_reason")
    assert_equal "That lesson isn't in your schedule.", Copy.refusal("not_found")
    assert_raises(KeyError) { Copy.refusal("no_such_code") }
    assert_equal "You already have a lesson at that time.", Copy.refusal("time_taken")
  end

  test "credit is always shown in hours and minutes, never credit hours or a verb that agrees" do
    refute Copy.respond_to?(:credit_hours)
    refute Copy.respond_to?(:credit_verb)
  end

  test "the held-time refusal names the learner and no weekday, as the week may be moved to another" do
    assert_equal "Ravi Nair's weekly lesson holds this time. Move or cancel that week's lesson first.",
                 Copy.held_by_series(recurring_series(:ravi_mondays))
    assert_equal "Chloe's weekly lesson holds this time. Move or cancel that week's lesson first.",
                 Copy.held_by_series(recurring_series(:chloe_saturdays))
  end

  test "a lesson length as a word before a noun: whole hours in hours, else minutes" do
    assert_equal [ "1-hour", "2-hour", "90-minute", "45-minute", "150-minute" ], [ 60, 120, 90, 45, 150 ].map { Copy.lesson_length(_1) }
  end

  # Seen in the browser, 23 Dec 2026: a lesson Mei paid for with a package said "it is charged in full".
  test "what a lesson that went ahead costs names the credit, the card, or both" do
    said = ->(lesson, **more) { Copy.full_charge(lesson, now: t("2026-12-12 09:15"), **more) }
    card, credit = lessons(:marcus_today), lessons(:chloe_today)
    assert_equal [ "it is charged in full", "the lesson is charged in full" ], [ said.(card), said.(card, it: "the lesson") ]
    assert_equal "1 h of credit is used", said.(credit)
    credit.reserved_credit_minutes = 30
    assert_equal "30 min of credit is used and S$40 is charged", said.(credit)
  end
end
