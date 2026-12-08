require "test_helper"

class RecurringSeriesTest < ActiveSupport::TestCase
  def build(**overrides)
    RecurringSeries.new({ coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: learners(:alex),
                          payer: users(:alex), weekday: 7, start_minute: 480, duration_minutes: 60, starts_on: Date.new(2026, 12, 13),
                          rate_cents: 8000 }.merge(overrides))
  end

  test "a weekly series is valid and defaults to repeating weekly" do
    series = build
    assert series.valid?
    assert_equal "weekly", series.repeats
  end

  test "weekday is 1 to 7, the start is inside the day and the duration is positive" do
    assert_not build(weekday: 0).valid?
    assert_not build(weekday: 8).valid?
    assert_not build(start_minute: 1440).valid?
    assert_not build(duration_minutes: 0).valid?
  end

  test "a series must say when it starts" do
    assert_not build(starts_on: nil).valid?
  end

  test "only weekly repeats exist" do
    assert_not build(repeats: "daily").valid?
  end

  test "a requested series starts out waiting for the coach" do
    assert_equal "waiting_for_coach", RecurringSeries.new.status
  end

  test "status is waiting_for_coach, waiting_for_student, active, declined, cancelled or ended" do
    assert_equal %w[waiting_for_coach waiting_for_student active declined cancelled ended], RecurringSeries::STATUSES
    RecurringSeries::STATUSES.each { |s| assert build(status: s).valid?, s }
    assert_not build(status: "paused").valid?
  end

  test "an end date can't be before the first lesson" do
    assert build(starts_on: Date.new(2026, 12, 16), weekday: 3, ends_on: Date.new(2026, 12, 16)).valid?
    assert_not build(starts_on: Date.new(2026, 12, 16), weekday: 3, ends_on: Date.new(2026, 12, 15)).valid?
  end

  test "a series keeps a snapshot of the rate, the cancellation window and the credits reserved for each lesson" do
    series = build
    assert series.valid?
    assert_equal [ 24, 0 ], [ series.cancellation_window_hours, series.reserved_credit_minutes ]
    assert_not build(rate_cents: nil).valid?
    assert_not build(rate_cents: 80.5).valid?
    assert_not build(cancellation_window_hours: -1).valid?
    assert_not build(reserved_credit_minutes: -60).valid?
  end

  test "court booker is the student, the coach or not said" do
    assert build(court_booker: "coach").valid?
    assert build(court_booker: nil).valid?
    assert_not build(court_booker: "nobody").valid?
  end

  test "the fixture series: the rate, credits and how far lessons are created" do
    assert_equal [ 8000 ], RecurringSeries.distinct.pluck(:rate_cents)
    assert_equal [ 60, 60, 0, 0 ], %i[chloe_saturdays ravi_mondays sarah_chen_thursdays sarah_koh_wednesdays].map { recurring_series(_1).reserved_credit_minutes }
    assert_equal [ Date.new(2027, 1, 2), Date.new(2026, 12, 28), Date.new(2026, 12, 31), nil ],
                 %i[chloe_saturdays ravi_mondays sarah_chen_thursdays sarah_koh_wednesdays].map { recurring_series(_1).lessons_created_until }
  end

  test "a series has its periods and changed weeks" do
    series = recurring_series(:chloe_saturdays)
    assert_equal [ t("2026-12-26 11:00") ], series.series_weeks.map(&:usual_starts_at)
    series.series_periods.create!(from_on: Date.new(2026, 12, 12), until_on: nil, offset_minutes: 1320)
    assert_equal 1, series.series_periods.count
  end

  test "the first lesson is on the series' weekday on or after starts_on, as Occurrences has it" do
    s = recurring_series(:sarah_koh_wednesdays)
    s.update!(starts_on: Date.new(2026, 12, 14))   # a Monday; the series is on Wednesdays
    assert_equal t("2026-12-16 19:00"), s.first_starts_at
    assert_equal Series::Occurrences.new(s).between(s.starts_on.in_time_zone, (s.starts_on + 14).in_time_zone).first.starts_at,
                 s.first_starts_at
    assert_equal t("2026-12-16 18:00"), s.answer_by
  end
end
