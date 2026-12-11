require "test_helper"

# Where New lesson's time starts (issue #261). Daniel's weekly hours are in the fixtures: Fri is his
# day off, Sat 7 am-12 pm and 4-7 pm, and he is on holiday Thu 24 - Sun 27 Dec.
class Coach::NextFreeTimeTest < ActiveSupport::TestCase
  def daniel = coach_profiles(:daniel)
  def next_free(at, length: 60) = Coach::NextFreeTime.call(daniel, length_minutes: length, now: t(at))

  test "on his day off it is the first free hour of his next working day" do
    assert_equal t("2026-12-12 07:00"), next_free("2026-12-11 09:00")
  end

  test "a holiday is skipped" do
    assert_equal t("2026-12-28 07:00"), next_free("2026-12-24 08:00")
  end

  test "a confirmed lesson is passed over" do
    taken = next_free("2026-12-11 09:00")
    Lesson.create!(lessons(:priya_done).attributes.except("id", "created_at", "updated_at")
                     .merge("starts_at" => taken, "ends_at" => taken + 1.hour, "status" => "confirmed"))
    assert_equal taken + 1.hour, next_free("2026-12-11 09:00")
  end

  test "an hour that has started is passed over" do
    assert_equal t("2026-12-12 07:00"), next_free("2026-12-12 06:59")
    assert_equal t("2026-12-12 08:00"), next_free("2026-12-12 07:05")
  end

  test "the length must fit inside one block of hours" do
    # Sat 11 am has an hour left before noon, so two hours start at 4 pm.
    assert_equal t("2026-12-12 16:00"), next_free("2026-12-12 10:30", length: 120)
  end

  test "with no weekly hours there is none" do
    daniel.weekly_availabilities.delete_all
    assert_nil next_free("2026-12-11 09:00")
  end
end
