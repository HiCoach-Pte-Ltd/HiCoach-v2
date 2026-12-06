require "test_helper"

class CoachHolidayTest < ActiveSupport::TestCase
  test "ends on or after it starts" do
    assert_not CoachHoliday.new(starts_on: "2026-12-27", ends_on: "2026-12-24").valid?
  end

  # Daniel's holiday is Thu 24 - Sun 27 Dec 2026.
  test "overlapping: any shared time is inside it, a lesson running past midnight into the first day too; touching is not" do
    daniel = coach_profiles(:daniel).id
    holiday = coach_holidays(:daniel_christmas)
    assert_equal holiday, CoachHoliday.overlapping(daniel, t("2026-12-23 23:30"), t("2026-12-24 00:30"))
    assert_equal holiday, CoachHoliday.overlapping(daniel, t("2026-12-27 23:30"), t("2026-12-28 00:30"))
    assert_equal holiday, CoachHoliday.overlapping(daniel, t("2026-12-25 10:00"), t("2026-12-25 11:00"))
    assert_nil CoachHoliday.overlapping(daniel, t("2026-12-23 23:00"), t("2026-12-24 00:00"))
    assert_nil CoachHoliday.overlapping(daniel, t("2026-12-28 00:00"), t("2026-12-28 01:00"))
    assert_nil CoachHoliday.overlapping(coach_profiles(:mei).id, t("2026-12-25 10:00"), t("2026-12-25 11:00"))
  end

  test "set_at defaults to now" do
    profile = coach_profiles(:daniel)
    holiday = CoachHoliday.create!(coach_profile: profile, starts_on: "2026-12-24", ends_on: "2026-12-27")
    assert_not_nil holiday.set_at
  end
end
