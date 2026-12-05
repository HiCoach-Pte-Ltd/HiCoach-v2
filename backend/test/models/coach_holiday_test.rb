require "test_helper"

class CoachHolidayTest < ActiveSupport::TestCase
  test "ends on or after it starts" do
    assert_not CoachHoliday.new(starts_on: "2026-12-27", ends_on: "2026-12-24").valid?
  end

  test "set_at defaults to now" do
    profile = CoachProfile.create!(user: users(:daniel))
    holiday = CoachHoliday.create!(coach_profile: profile, starts_on: "2026-12-24", ends_on: "2026-12-27")
    assert_not_nil holiday.set_at
  end
end
