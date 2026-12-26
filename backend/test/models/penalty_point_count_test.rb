require "test_helper"

# How many penalty points count now, and hiding from search (spec, "Cancellations": points reset 14
# days after the last one; Decided 9 Dec 2026: hidden at 5 or more, shown again as soon as fewer).
class PenaltyPointCountTest < ActiveSupport::TestCase
  def coach = coach_profiles(:daniel)

  def staff = @staff ||= User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: %w[admin])

  def point_at(time)
    PenaltyPoint.create!(coach_profile: coach, reason: "added_by_staff", added_by: staff, note: "Test", given_at: t(time))
  end

  test "every point since the last gap of more than 14 days counts" do
    point_at("2026-11-01 10:00")
    point_at("2026-11-20 10:00")
    point_at("2026-12-01 10:00")
    point_at("2026-12-10 10:00")
    assert_equal 3, coach.penalty_points_now(t("2026-12-12 10:00"))
  end

  test "none count once 14 days have passed since the last one" do
    point_at("2026-12-01 10:00")
    assert_equal 1, coach.penalty_points_now(t("2026-12-15 10:00"))
    assert_equal 0, coach.penalty_points_now(t("2026-12-15 10:01"))
  end

  test "a gap of exactly 14 days between two points resets nothing, a minute more does" do
    point_at("2026-12-01 10:00")
    point_at("2026-12-15 10:00")
    assert_equal 2, coach.penalty_points_now(t("2026-12-15 12:00"))
    point_at("2026-12-29 10:01")
    assert_equal 1, coach.reload.penalty_points_now(t("2026-12-29 12:00"))
  end

  test "a removed point doesn't count, and a point not yet given doesn't either" do
    removed = point_at("2026-12-10 10:00")
    point_at("2026-12-11 10:00")
    point_at("2026-12-20 10:00")
    removed.update!(removed_at: t("2026-12-11 12:00"), removed_by: staff, removed_note: "Student asked")
    assert_equal 1, coach.penalty_points_now(t("2026-12-12 10:00"))
  end

  test "hidden from search at 5 points, and shown again as soon as there are fewer" do
    points = 5.times.map { point_at("2026-12-1#{_1} 10:00") }
    now = t("2026-12-15 12:00")
    assert coach.hidden_from_search?(now)

    points.first.update!(removed_at: now, removed_by: staff, removed_note: "Weather, not the coach")
    assert_not coach.reload.hidden_from_search?(now)
  end

  test "a staff point needs who added it and why, and is for no lesson" do
    assert_not PenaltyPoint.new(coach_profile: coach, reason: "added_by_staff").valid?
    point = PenaltyPoint.new(coach_profile: coach, reason: "added_by_staff", added_by: staff, note: "No-show", lesson: lessons(:priya_next_sunday))
    assert_not point.valid?
    assert PenaltyPoint.new(coach_profile: coach, reason: "added_by_staff", added_by: staff, note: "No-show").valid?
  end

  test "a removed point needs who removed it and why" do
    point = point_at("2026-12-10 10:00")
    assert_not point.update(removed_at: t("2026-12-11 10:00"))
  end
end
