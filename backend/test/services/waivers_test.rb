require "test_helper"

class WaiversTest < ActiveSupport::TestCase
  test "steps of 5 minutes up to the maximum" do
    assert_equal 5, Waivers::STEP_MINUTES
    assert_equal (5..60).step(5).to_a, Waivers.steps(60)
    assert_equal [ 5, 10, 15, 20, 25, 30 ], Waivers.steps(30)
  end

  test "a maximum that is not a multiple of 5 is the last step" do
    assert_equal [ 55, 60, 62 ], Waivers.steps(62).last(3)
    assert_equal [ 3 ], Waivers.steps(3)
  end

  test "nothing to waive has no steps" do
    assert_equal [], Waivers.steps(0)
  end

  test "the most a waiver can give: the lesson's length less what the rules give back, never below 0" do
    assert_equal [ 60, 30, 0, 0 ], [ [ 60, 0 ], [ 60, 30 ], [ 60, 60 ], [ 45, 90 ] ].map { |len, back| Waivers.max_minutes(lesson_minutes: len, credit_back_minutes: back) }
  end
end
