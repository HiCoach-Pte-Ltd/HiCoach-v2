require "test_helper"

module Series
  class ClashTest < ActiveSupport::TestCase
    def occ(name) = Occurrences.new(recurring_series(name))

    test "settled_on is the last date anything changes the weekly pattern" do
      assert_equal Date.new(2026, 12, 16), occ(:sarah_koh_wednesdays).settled_on
      SeriesPeriod.create!(recurring_series: recurring_series(:sarah_koh_wednesdays), from_on: Date.new(2027, 1, 6),
                           until_on: Date.new(2027, 1, 20), offset_minutes: 60)
      assert_equal Date.new(2027, 1, 20), Occurrences.new(recurring_series(:sarah_koh_wednesdays).reload).settled_on
    end

    test "week_at ignores a skipped week" do
      assert_equal t("2026-12-31 18:00"), Clash.week_at(occ(:sarah_chen_thursdays), t("2026-12-31 18:30"), t("2026-12-31 19:30")).starts_at
      assert_nil Clash.week_at(occ(:sarah_chen_thursdays), t("2026-12-24 18:30"), t("2026-12-24 19:30"))
    end

    test "two series meet in the first week they share, or never" do
      koh = recurring_series(:sarah_koh_wednesdays)
      later = koh.dup.tap { _1.update!(learner: learners(:marcus), payer: users(:marcus), starts_on: Date.new(2027, 3, 3)) }
      shared = Clash.first_shared_week(Occurrences.new(koh), Occurrences.new(later), from: t("2026-12-12 08:45"))
      assert_equal t("2027-03-03 19:00"), shared.starts_at
      assert_nil Clash.first_shared_week(occ(:sarah_koh_wednesdays), occ(:ravi_mondays), from: t("2026-12-12 08:45"))
    end

    test "a period that moves one series onto the other's day later on is found" do
      koh = recurring_series(:sarah_koh_wednesdays)
      SeriesPeriod.create!(recurring_series: recurring_series(:ravi_mondays), from_on: Date.new(2027, 2, 1), until_on: nil,
                           offset_minutes: 2 * 24 * 60)
      shared = Clash.first_shared_week(Occurrences.new(koh), occ(:ravi_mondays), from: t("2026-12-12 08:45"))
      assert_equal t("2027-02-03 19:00"), shared.starts_at
    end
  end
end
