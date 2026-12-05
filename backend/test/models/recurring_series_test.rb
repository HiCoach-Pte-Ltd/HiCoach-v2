require "test_helper"

class RecurringSeriesTest < ActiveSupport::TestCase
  def build(**overrides)
    RecurringSeries.new({ coach_profile: coach_profiles(:daniel), sport: sports(:tennis), learner: learners(:alex),
                          payer: users(:alex), weekday: 7, start_minute: 480, duration_minutes: 60 }.merge(overrides))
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

  test "only weekly repeats exist" do
    assert_not build(repeats: "daily").valid?
  end
end
