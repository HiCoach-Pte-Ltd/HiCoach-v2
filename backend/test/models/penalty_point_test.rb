require "test_helper"

class PenaltyPointTest < ActiveSupport::TestCase
  def give_point(lesson_name, reason: "cancelled_within_24_hours")
    PenaltyPoint.create!(coach_profile: coach_profiles(:daniel), lesson: lessons(lesson_name), reason: reason)
  end

  test "one point per lesson" do
    give_point(:priya_next_sunday)
    assert_raises(ActiveRecord::RecordInvalid) { give_point(:priya_next_sunday) }
  end

  test "the two reasons, and when it was given" do
    travel_to t("2026-12-12 08:45") do
      point = give_point(:priya_next_sunday)
      assert_equal t("2026-12-12 08:45"), point.given_at
    end
    assert give_point(:alex_next_sunday, reason: "holiday_within_24_hours").persisted?
    assert_raises(ActiveRecord::RecordInvalid) { give_point(:marcus_today, reason: "weather") }
  end

  test "a point is for a lesson or for a class: one with neither is refused" do
    point = PenaltyPoint.new(coach_profile: coach_profiles(:daniel), reason: "cancelled_within_24_hours")
    assert_not point.valid?
    assert_equal [ "is for a lesson or for a class" ], point.errors[:base]
  end

  test "a coach's points" do
    give_point(:priya_next_sunday)
    assert_equal 1, coach_profiles(:daniel).penalty_points.count
    assert_equal 0, coach_profiles(:mei).penalty_points.count
  end
end
