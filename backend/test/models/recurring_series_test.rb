require "test_helper"

class RecurringSeriesTest < ActiveSupport::TestCase
  def build(**overrides)
    RecurringSeries.new({ coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: learners(:alex),
                          payer: users(:alex), weekday: 7, start_minute: 480, duration_minutes: 60, starts_on: Date.new(2026, 12, 13) }.merge(overrides))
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

  test "status is waiting_for_coach, active, declined or cancelled" do
    assert_equal %w[waiting_for_coach active declined cancelled], RecurringSeries::STATUSES
    RecurringSeries::STATUSES.each { |s| assert build(status: s).valid?, s }
    assert_not build(status: "paused").valid?
  end
end
