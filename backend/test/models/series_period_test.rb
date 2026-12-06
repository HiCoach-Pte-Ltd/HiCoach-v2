require "test_helper"

class SeriesPeriodTest < ActiveSupport::TestCase
  def build(**overrides)
    SeriesPeriod.new({ recurring_series: recurring_series(:chloe_saturdays), from_on: Date.new(2026, 12, 12),
                       until_on: Date.new(2027, 1, 2), offset_minutes: 22 * 60 }.merge(overrides))
  end

  test "a period with an end date, or with none (for good)" do
    assert build.valid?
    assert build(until_on: nil).valid?
  end

  test "it can come from a reschedule request" do
    request = RescheduleRequest.create!(lesson: lessons(:chloe_today), requested_by: users(:daniel), scope: "until",
                                        until_on: Date.new(2027, 1, 2), new_starts_at: t("2026-12-13 09:00"), new_ends_at: t("2026-12-13 10:00"))
    assert_equal request, build(reschedule_request: request).tap(&:save!).reload.reschedule_request
  end

  test "it needs a start date and a whole number of minutes" do
    refute build(from_on: nil).valid?
    refute build(offset_minutes: nil).valid?
    refute build(offset_minutes: 1.5).valid?
  end

  test "a period moves a week by less than a week, so never onto another week" do
    assert build(offset_minutes: 7 * 1440 - 1).valid?
    assert build(offset_minutes: -(7 * 1440 - 1)).valid?
    refute build(offset_minutes: 7 * 1440).valid?
    refute build(offset_minutes: -7 * 1440).valid?
  end

  test "the end date is after the start date" do
    refute build(until_on: Date.new(2026, 12, 12)).valid?
    refute build(until_on: Date.new(2026, 12, 5)).valid?
  end
end
