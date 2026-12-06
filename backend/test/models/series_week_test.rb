require "test_helper"

class SeriesWeekTest < ActiveSupport::TestCase
  def build(**overrides)
    SeriesWeek.new({ recurring_series: recurring_series(:ravi_mondays), usual_starts_at: t("2027-01-18 19:00"),
                     status: "skipped", reason: "holiday" }.merge(overrides))
  end

  test "one change per series week" do
    SeriesWeek.create!(recurring_series: recurring_series(:ravi_mondays), usual_starts_at: t("2027-01-18 19:00"), status: "skipped", reason: "holiday")
    assert_raises(ActiveRecord::RecordInvalid) { SeriesWeek.create!(recurring_series: recurring_series(:ravi_mondays), usual_starts_at: t("2027-01-18 19:00"), status: "skipped", reason: "taken") }
  end

  test "the same week of another series is its own change" do
    build.save!
    assert build(recurring_series: recurring_series(:sarah_chen_thursdays)).valid?
  end

  test "a moved week has its own times; a skipped one has none" do
    refute SeriesWeek.new(recurring_series: recurring_series(:ravi_mondays), usual_starts_at: t("2027-01-18 19:00"), status: "moved", reason: "coach_choice").valid?
    assert build(status: "moved", reason: "coach_choice", starts_at: t("2027-01-19 18:00"), ends_at: t("2027-01-19 19:00")).valid?
    refute build(starts_at: t("2027-01-19 18:00"), ends_at: t("2027-01-19 19:00")).valid?
  end

  test "a moved week ends after it starts" do
    refute build(status: "moved", reason: "coach_choice", starts_at: t("2027-01-19 18:00"), ends_at: t("2027-01-19 18:00")).valid?
  end

  test "status and reason only accept their listed values" do
    %w[holiday student_holiday taken coach_choice coach].each { assert build(reason: _1).valid?, _1 }
    refute build(reason: "weather").valid?
    refute build(status: "cancelled").valid?
  end

  test "Daniel's fixture holiday skips Sarah Chen's and Chloe's weeks inside it" do
    weeks = SeriesWeek.where(coach_holiday: coach_holidays(:daniel_christmas)).order(:usual_starts_at)
    assert_equal [ [ "Sarah Chen", t("2026-12-24 18:00") ], [ "Chloe", t("2026-12-26 11:00") ] ],
                 weeks.map { [ _1.recurring_series.learner.name, _1.usual_starts_at ] }
    assert weeks.all? { _1.status == "skipped" && _1.reason == "holiday" }
  end
end
