require "test_helper"

module Series
  class HoldsTest < ActiveSupport::TestCase
    def coach = coach_profiles(:daniel)

    test "test_holds_beyond_created_weeks" do
      assert_equal recurring_series(:ravi_mondays), Holds.holder(coach, t("2027-01-18 19:00"), t("2027-01-18 20:00"))
      assert_nil Holds.holder(coach, t("2027-01-18 18:00"), t("2027-01-18 19:00"))   # touching only
    end

    test "inside the created weeks the lesson row decides, not the hold" do
      assert_nil Holds.holder(coach, t("2026-12-21 19:00"), t("2026-12-21 20:00"))   # ravi_nair_dec_21 exists
      assert_nil Holds.holder(coach, t("2026-12-28 19:00"), t("2026-12-28 20:00"))   # the last created week
    end

    test "test_moved_week_is_free" do
      SeriesWeek.create!(recurring_series: recurring_series(:ravi_mondays), usual_starts_at: t("2027-01-18 19:00"), status: "moved",
                         starts_at: t("2027-01-19 19:00"), ends_at: t("2027-01-19 20:00"), reason: "coach_choice")
      assert_nil Holds.holder(coach, t("2027-01-18 19:00"), t("2027-01-18 20:00"))
      assert_equal recurring_series(:ravi_mondays), Holds.holder(coach, t("2027-01-19 19:00"), t("2027-01-19 20:00"))
    end

    test "a created week whose lesson was cancelled or moved is free, whatever lessons_created_until says" do
      recurring_series(:ravi_mondays).update!(lessons_created_until: nil)
      lessons(:ravi_nair_dec_21).update!(status: "cancelled")
      lessons(:ravi_nair_dec_28).move_to!(t("2026-12-29 07:00"), t("2026-12-29 08:00"))
      assert_nil Holds.holder(coach, t("2026-12-21 19:00"), t("2026-12-21 20:00"))
      assert_nil Holds.holder(coach, t("2026-12-28 19:00"), t("2026-12-28 20:00"))
      assert_equal recurring_series(:ravi_mondays), Holds.holder(coach, t("2027-01-04 19:00"), t("2027-01-04 20:00"))   # not created yet
    end

    test "a skipped week is free" do
      SeriesWeek.create!(recurring_series: recurring_series(:ravi_mondays), usual_starts_at: t("2027-01-18 19:00"), status: "skipped", reason: "holiday")
      assert_nil Holds.holder(coach, t("2027-01-18 19:00"), t("2027-01-18 20:00"))
    end

    test "during a period the series holds only its new time; after it, the usual time again" do
      SeriesPeriod.create!(recurring_series: recurring_series(:ravi_mondays), from_on: Date.new(2027, 1, 11), until_on: Date.new(2027, 1, 25), offset_minutes: 24 * 60)
      assert_nil Holds.holder(coach, t("2027-01-18 19:00"), t("2027-01-18 20:00"))
      assert_equal recurring_series(:ravi_mondays), Holds.holder(coach, t("2027-01-19 19:00"), t("2027-01-19 20:00"))
      assert_equal recurring_series(:ravi_mondays), Holds.holder(coach, t("2027-02-01 19:00"), t("2027-02-01 20:00"))
    end

    test "a series that is not active holds nothing" do
      assert_nil Holds.holder(coach, t("2027-01-20 19:00"), t("2027-01-20 20:00"))   # Sarah Koh's waiting Wednesdays
    end

    test "everything held over a long time, asked for at once: no week that has a lesson, was skipped or is another series'" do
      ravi = recurring_series(:ravi_mondays)
      SeriesWeek.create!(recurring_series: ravi, usual_starts_at: t("2027-01-11 19:00"), status: "skipped", reason: "holiday")
      SeriesWeek.create!(recurring_series: ravi, usual_starts_at: t("2027-01-18 19:00"), status: "moved",
                         starts_at: t("2027-01-19 19:00"), ends_at: t("2027-01-19 20:00"), reason: "coach_choice")
      held = ->(**options) { Holds.checker(coach, **options).holds(t("2026-12-20 00:00"), t("2027-01-26 00:00")).select { _1.first == ravi }.map(&:second) }
      assert_equal [ t("2027-01-04 19:00"), t("2027-01-19 19:00"), t("2027-01-25 19:00") ], held.call
      assert_empty held.call(except: ravi)

      ravi.update!(lessons_created_until: nil)
      assert_equal [ t("2027-01-04 19:00"), t("2027-01-19 19:00"), t("2027-01-25 19:00") ], held.call, "21 and 28 December have their lessons"
    end

    test "except leaves one series out" do
      assert_nil Holds.holder(coach, t("2027-01-18 19:00"), t("2027-01-18 20:00"), except: recurring_series(:ravi_mondays))
    end

    test "another coach's series holds nothing of this coach's time" do
      assert_nil Holds.holder(coach_profiles(:mei), t("2027-01-18 19:00"), t("2027-01-18 20:00"))
    end
  end
end
