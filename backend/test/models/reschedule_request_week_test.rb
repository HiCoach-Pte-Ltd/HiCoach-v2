require "test_helper"

class RescheduleRequestWeekTest < ActiveSupport::TestCase
  def request
    @request ||= RescheduleRequest.create!(lesson: lessons(:chloe_today), requested_by: users(:daniel), scope: "all_later",
                                           new_starts_at: t("2026-12-13 09:00"), new_ends_at: t("2026-12-13 10:00"))
  end

  def build(**overrides)
    RescheduleRequestWeek.new({ reschedule_request: request, usual_starts_at: t("2026-12-19 11:00"), choice: "skip" }.merge(overrides))
  end

  test "a skipped week has no new time; a moved one has its own" do
    assert build.valid?
    refute build(new_starts_at: t("2026-12-19 17:00"), new_ends_at: t("2026-12-19 18:00")).valid?
    assert build(choice: "move", new_starts_at: t("2026-12-19 17:00"), new_ends_at: t("2026-12-19 18:00")).valid?
    refute build(choice: "move").valid?
    refute build(choice: "move", new_starts_at: t("2026-12-19 17:00"), new_ends_at: t("2026-12-19 17:00")).valid?
  end

  test "choice is skip or move" do
    refute build(choice: "maybe").valid?
  end

  test "one choice per week of a request" do
    build.save!
    refute build.valid?
    assert_equal 1, request.reschedule_request_weeks.count
  end
end
