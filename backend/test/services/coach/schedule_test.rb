require "test_helper"

class Coach::ScheduleTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def schedule(**options) = Coach::Schedule.new(coach, **{ now: now }.merge(options)).call

  test "the default range is four weeks from this week's Monday" do
    s = schedule
    assert_equal [ "2026-12-07", "2027-01-03" ], [ s[:from], s[:to] ]
  end

  test "a lesson late on a Singapore Sunday is in that week although it is Sunday afternoon in UTC" do
    late = lessons(:alex_next_sunday)
    late.update!(starts_at: t("2026-12-13 23:30"), ends_at: t("2026-12-14 00:30"))
    s = schedule(from: Date.new(2026, 12, 7), to: Date.new(2026, 12, 13))
    assert_includes s[:lessons].map { _1[:id] }, late.id
  end

  test "to is inclusive: the whole of the last day is in, the next day's first minute is out" do
    lessons(:alex_next_sunday).update!(starts_at: t("2026-12-13 23:30"), ends_at: t("2026-12-14 00:30"))
    lessons(:priya_next_sunday).update!(starts_at: t("2026-12-14 00:00"), ends_at: t("2026-12-14 01:00"))
    s = schedule(from: Date.new(2026, 12, 7), to: Date.new(2026, 12, 13))
    assert_includes s[:lessons].map { _1[:id] }, lessons(:alex_next_sunday).id
    assert_not_includes s[:lessons].map { _1[:id] }, lessons(:priya_next_sunday).id
  end

  test "lessons are in start order and only confirmed, completed or waiting for the student" do
    lessons(:marcus_today).update!(status: "waiting_for_student")
    lessons(:chloe_today).update!(status: "declined")
    s = schedule(from: Date.new(2026, 12, 12), to: Date.new(2026, 12, 15))
    # James Wong's cancelled 4 pm lesson, Chloe's declined one and James Wu's and Priya's requests are out
    assert_equal [ "Marcus Tan", "Priya Lim", "Alex Tan", "Ravi Nair" ], s[:lessons].map { _1[:learner_name] }
    assert_equal "waiting_for_student", s[:lessons].first[:status]
    assert_equal s[:lessons].map { _1[:starts_at] }.sort, s[:lessons].map { _1[:starts_at] }
  end

  test "the sample weeks w2-w4 carry their repeating series and Chloe's 2 Jan lesson" do
    cards = schedule[:lessons]
    assert_equal [ { weekday: 1 } ] * 3, cards.select { _1[:learner_name] == "Ravi Nair" }.map { _1[:series] }
    assert_equal [ { weekday: 4 } ] * 2, cards.select { _1[:learner_name] == "Sarah Chen" }.map { _1[:series] }
    assert_equal "2027-01-02T11:00:00+08:00", cards.last[:starts_at]
    assert_equal "Chloe", cards.last[:learner_name]
  end

  test "a waiting reschedule shows on the lesson" do
    alex = schedule[:lessons].find { _1[:learner_name] == "Alex Tan" && _1[:starts_at].start_with?("2026-12-13") }
    assert_equal "2026-12-13T07:00:00+08:00", alex.dig(:reschedule, :new_starts_at)
  end

  test "the holiday Thu 24 - Sun 27 Dec is listed and its lessons are not" do
    s = schedule
    assert_equal [ { id: coach_holidays(:daniel_christmas).id, starts_on: "2026-12-24", ends_on: "2026-12-27" } ], s[:holidays]
    assert_empty s[:lessons].select { _1[:starts_at].between?("2026-12-24", "2026-12-28") }
  end

  test "a holiday that only partly overlaps the range is listed whole; one outside is not" do
    s = schedule(from: Date.new(2026, 12, 26), to: Date.new(2027, 1, 1))
    assert_equal [ { id: coach_holidays(:daniel_christmas).id, starts_on: "2026-12-24", ends_on: "2026-12-27" } ], s[:holidays]
    assert_empty schedule(from: Date.new(2026, 12, 28), to: Date.new(2027, 1, 3))[:holidays]
    assert_equal 1, schedule(from: Date.new(2026, 12, 27), to: Date.new(2026, 12, 27))[:holidays].size
  end

  test "busy blocks overlapping the range are listed, and only the coach's own" do
    s = schedule
    assert_equal [ { starts_at: "2026-12-15T19:00:00+08:00", ends_at: "2026-12-15T21:00:00+08:00" } ], s[:busy]
    assert s[:calendar_connected]
  end

  test "a busy block that starts before the range and runs into it is listed" do
    CalendarBusyBlock.create!(calendar_connection: calendar_connections(:daniel), starts_at: t("2026-12-06 23:00"), ends_at: t("2026-12-07 01:00"))
    assert_equal 2, schedule[:busy].size
    assert_equal 1, schedule(from: Date.new(2026, 12, 14), to: Date.new(2026, 12, 20))[:busy].size
    assert_equal 1, schedule(from: Date.new(2026, 12, 6), to: Date.new(2026, 12, 6))[:busy].size
  end

  test "busy blocks are sent only when a calendar is connected" do
    calendar_connections(:daniel).destroy
    s = schedule
    assert_equal false, s[:calendar_connected]
    assert_empty s[:busy]
  end

  test "requests_waiting counts lesson, series and reschedule requests" do
    assert_equal 4, schedule[:requests_waiting]
  end

  test "another coach's lessons, holidays and busy blocks never appear" do
    s = schedule
    assert_not_includes s[:lessons].map { _1[:learner_name] }, "Nina Park"
    assert_not_includes s[:holidays].map { _1[:starts_on] }, "2026-12-14"
    assert_not_includes s[:busy].map { _1[:starts_at] }, "2026-12-14T13:00:00+08:00"
    mei = Coach::Schedule.new(coach_profiles(:mei), now: now).call
    assert_equal [ "Nina Park" ], mei[:lessons].map { _1[:learner_name] }.uniq
    assert_equal 1, mei[:requests_waiting]
  end

  test "a bad range is refused with the reason" do
    error = assert_raises(Coach::Schedule::InvalidRange) { schedule(from: Date.new(2026, 12, 7), to: Date.new(2026, 12, 6)) }
    assert_equal "invalid_date", error.code
    error = assert_raises(Coach::Schedule::InvalidRange) { schedule(from: Date.new(2026, 12, 1), to: Date.new(2027, 2, 1)) }
    assert_equal "range_too_long", error.code
  end

  test "42 days is the longest range allowed" do
    assert schedule(from: Date.new(2026, 12, 7), to: Date.new(2027, 1, 17))
    assert_raises(Coach::Schedule::InvalidRange) { schedule(from: Date.new(2026, 12, 7), to: Date.new(2027, 1, 18)) }
  end

  test "building the schedule does not query once per lesson" do
    # 15, not 14, since the cards carry the students' previous private notes: one query for the whole list.
    # 16 with the coach's group classes: one more query (two more when there are classes).
    # 17 with the credit that pays for the lessons: one more query (a fixed few more when a package
    # pays for one).
    # 19 with students' weather reports and no-show reports in the number of requests waiting: one
    # more query each. 20 with lost card holds: one more. 21 with students' disagreements: one more.
    # 22 with classes cancelled late: one more. 23 with whether weather stopped each lesson: one more.
    # 24 with the "card missing" flag (Payments::CardGrace): one more.
    # The fee the lessons were booked at isn't in the count: it is read above.
    # 26 with the changes to the weekly lessons' day and time: one more.
    Fees.find(Fees.first.id)   # read once for the process: read here, whichever test runs first
    queries = count_queries { schedule }
    assert_operator queries, :<=, 26
  end

  private

  def count_queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end
end
