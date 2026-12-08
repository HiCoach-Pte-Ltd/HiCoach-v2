require "test_helper"

class ChatAwakeTimeTest < ActiveSupport::TestCase
  def counted(from, to) = Chat::AwakeTime.seconds(t(from), t(to))

  test "daytime counts in full" do
    assert_equal 45 * 60, counted("2026-12-12 14:00", "2026-12-12 14:45")
  end

  test "the hours from 10 pm to 10 am aren't counted (the spec's two examples)" do
    assert_equal 30 * 60, counted("2026-12-11 23:00", "2026-12-12 10:30")
    assert_equal 45 * 60, counted("2026-12-11 21:30", "2026-12-12 10:15")
  end

  test "a message and its reply both in the night count nothing" do
    assert_equal 0, counted("2026-12-11 23:00", "2026-12-12 07:00")
  end

  test "each whole day in between adds its 12 counted hours" do
    assert_equal (2 + 12 + 1) * 3600, counted("2026-12-10 20:00", "2026-12-12 11:00")
  end

  test "nothing is counted backwards" do
    assert_equal 0, counted("2026-12-12 12:00", "2026-12-12 11:00")
    assert_equal 0, counted("2026-12-12 12:00", "2026-12-12 12:00")
  end
end
