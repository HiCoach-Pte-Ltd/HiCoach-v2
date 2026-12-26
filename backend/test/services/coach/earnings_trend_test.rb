require "test_helper"

class Coach::EarningsTrendTest < ActiveSupport::TestCase
  # A coach with no earnings in the sample data, so every figure here is the test's own.
  def coach = coach_profiles(:new_coach)

  def trend(period = nil, at: t("2026-12-12 08:45"))
    Coach::EarningsTrend.new(coach, period: period, now: at).call
  end

  def earn(cents, at, source: "lesson_charge", coach_profile: coach)
    CoachEarning.create!(coach_profile: coach_profile, amount_cents: cents, source: source, earned_at: t(at))
  end

  def figures(result) = result[:points].map { [ _1[:label], _1[:cents] ] }

  test "12 months, month by month, from the first earning, with this month so far" do
    earn(40_000, "2026-10-03 11:00")
    earn(7_628, "2026-10-31 23:30") # still October in Singapore
    earn(50_000, "2026-11-07 11:00")
    earn(12_000, "2026-12-05 11:00")
    result = trend
    assert_equal "12m", result[:period]
    assert_equal "month", result[:unit]
    assert_equal [ [ "Oct", 47_628 ], [ "Nov", 50_000 ], [ "Dec", 12_000 ] ], figures(result)
    assert_equal [ false, false, true ], result[:points].map { _1[:so_far] }
    assert_equal [ "2026-10-01", "October 2026" ], result[:points].first.values_at(:starts_on, :long_label)
    assert_equal 109_628, result[:total_cents]
    assert_equal "S$1,096.28 in the last 12 months", result[:total_line]
    assert_equal 48_800, result[:average_cents], "October and November only, to the whole dollar"
    assert_equal "S$488 a month on average, Oct to Nov", result[:average_line]
  end

  test "a coach moved from the old app reads that it isn't counted, while the period began before the move" do
    V1Import.create!(v1_table: "coaches", v1_id: SecureRandom.uuid, v2_table: "coach_profiles", v2_id: coach.id, created_at: t("2026-10-01 01:00"))
    earn(40_000, "2026-10-03 11:00")
    lines = ->(at) { %w[3m 12m 2026 all].map { trend(_1, at: t(at))[:total_line] } }
    assert_equal [ "S$400 in the last 3 months, not counting the old app", "S$400 in the last 12 months, not counting the old app",
                   "S$400 in 2026, not counting the old app", "S$400 in total, not counting the old app" ], lines.("2026-12-12 08:45")
    assert_equal [ "S$0 in the last 3 months", "S$400 in the last 12 months, not counting the old app" ], lines.("2027-01-04 08:45").first(2)
    assert_equal "S$400 in the last 12 months", lines.("2027-09-02 08:45").second, "October 2026 began on the day of the move"
    assert_equal "S$0 in the last 12 months", lines.("2027-10-02 08:45").second
    assert_equal "S$0 in 2027", trend("2027", at: t("2027-10-02 08:45"))[:total_line]
    in_months = Coach::EarningsTrend.new(coach, months: [ Date.new(2026, 10, 1) ], now: t("2026-12-12 08:45")).call
    assert_equal "S$400 in these months", in_months[:total_line], "Earnings says it above its own graph"
  end

  test "a month with nothing earned after the first earning shows S$0" do
    earn(40_000, "2026-09-10 11:00")
    earn(10_000, "2026-11-10 11:00")
    assert_equal [ [ "Sep", 40_000 ], [ "Oct", 0 ], [ "Nov", 10_000 ], [ "Dec", 0 ] ], figures(trend)
    assert_equal 16_700, trend[:average_cents], "S$500 over three full months is S$166.67, shown as S$167"
  end

  test "3 months, week by week, Monday to Sunday in Singapore" do
    earn(10_000, "2026-11-29 23:30") # Sunday night: the week of Mon 23 Nov
    earn(20_000, "2026-11-30 00:15") # Monday: the week of 30 Nov
    earn(5_000, "2026-12-09 18:00")  # this week, so far
    result = trend("3m")
    assert_equal "week", result[:unit]
    assert_equal [ [ "23 Nov", 10_000 ], [ "30 Nov", 20_000 ], [ "7 Dec", 5_000 ] ], figures(result)
    assert_equal "Week of 23 Nov", result[:points].first[:long_label]
    assert_equal [ false, false, true ], result[:points].map { _1[:so_far] }
    assert_equal "S$150 a week on average", result[:average_line]
    assert_equal "S$350 in the last 3 months", result[:total_line]
  end

  test "3 months is the last 13 weeks for a coach who earned before them" do
    earn(10_000, "2026-01-10 11:00")
    result = trend("3m")
    assert_equal 13, result[:points].size
    assert_equal "2026-09-14", result[:points].first[:starts_on]
    assert_equal "2026-12-07", result[:points].last[:starts_on]
    assert_equal 0, result[:total_cents]
  end

  test "each year the coach earned in is a period, the newest first; a past year has nothing so far" do
    earn(30_000, "2026-11-10 11:00")
    earn(20_000, "2027-01-15 11:00")
    at = t("2027-02-10 09:00")
    assert_equal [ "3 months", "12 months", "2027", "2026", "All time" ], trend(at: at)[:periods].map { _1[:label] }

    year = trend("2026", at: at)
    assert_equal [ [ "Nov", 30_000 ], [ "Dec", 0 ] ], figures(year)
    assert_equal [ false, false ], year[:points].map { _1[:so_far] }
    assert_equal "S$300 in 2026", year[:total_line]

    assert_equal [ [ "Jan", 20_000 ], [ "Feb", 0 ] ], figures(trend("2027", at: at))
  end

  test "a period across two years names the year where each begins" do
    earn(30_000, "2026-11-10 11:00")
    earn(20_000, "2027-01-15 11:00")
    labels = trend("12m", at: t("2027-02-10 09:00"))[:points].map { _1[:label] }
    assert_equal [ "Nov 2026", "Dec", "Jan 2027", "Feb" ], labels
  end

  test "all time runs from the first earning to this month" do
    earn(30_000, "2025-06-10 11:00")
    result = trend("all")
    assert_equal 19, result[:points].size
    assert_equal [ "Jun 2025", "2025-06-01" ], result[:points].first.values_at(:label, :starts_on)
    assert_equal "S$300 in total", result[:total_line]
  end

  test "a chargeback takes its amount off, and another coach's earnings are not counted" do
    earn(50_000, "2026-11-07 11:00")
    earn(-8_000, "2026-11-20 11:00", source: "chargeback")
    earn(99_999, "2026-11-08 11:00", coach_profile: coach_profiles(:mei))
    assert_equal [ [ "Nov", 42_000 ], [ "Dec", 0 ] ], figures(trend)
    assert_equal "S$420 a month on average, Nov", trend[:average_line], "one month is named alone"
  end

  test "with only this month so far there is no average" do
    earn(12_000, "2026-12-05 11:00")
    result = trend
    assert_nil result[:average_cents]
    assert_nil result[:average_line]
    assert_equal "S$120 in the last 12 months", result[:total_line]
  end

  test "beside the average months the line names the months it counts, and one month alone is no average" do
    earn(40_000, "2026-10-03 11:00")
    earn(50_000, "2026-11-07 11:00")
    on = ->(from, count, at) { Coach::EarningsTrend.new(coach, months: count.times.map { Date.new(2026, from, 1) >> _1 }, now: t(at)).call }

    assert_equal [ 45_000, "S$450 a month on average, Oct to Nov" ], on.(10, 3, "2026-12-12 08:45").values_at(:average_cents, :average_line)
    assert_equal "S$225 a month on average, Oct 2026 to Jan 2027", on.(10, 5, "2027-02-12 08:45")[:average_line]
    assert_equal [ nil, nil ], on.(11, 2, "2026-12-12 08:45").values_at(:average_cents, :average_line)
    assert_equal [ nil, nil ], on.(12, 1, "2026-12-12 08:45").values_at(:average_cents, :average_line)
  end

  test "a period that isn't offered falls back to 12 months" do
    earn(12_000, "2026-11-05 11:00")
    assert_equal "12m", trend("2019")[:period]
    assert_equal "12m", trend("weekly")[:period]
    assert_equal "12m", trend(nil)[:period]
  end

  test "a coach who has never earned has no points and no years" do
    result = trend
    assert_empty result[:points]
    assert_equal %w[3m 12m all], result[:periods].map { _1[:key] }
    assert_nil result[:total_line]
    assert_nil result[:average_line]
  end
end
