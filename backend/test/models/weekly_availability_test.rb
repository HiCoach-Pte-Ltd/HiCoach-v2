require "test_helper"

class WeeklyAvailabilityTest < ActiveSupport::TestCase
  test "end after start, inside the day" do
    assert_not WeeklyAvailability.new(weekday: 1, start_minute: 600, end_minute: 540).valid?
    assert_not WeeklyAvailability.new(weekday: 8, start_minute: 0, end_minute: 60).valid?
  end

  test "a normal window is valid" do
    profile = CoachProfile.create!(user: users(:daniel))
    assert WeeklyAvailability.new(coach_profile: profile, weekday: 7, start_minute: 540, end_minute: 1080).valid?
  end
end
