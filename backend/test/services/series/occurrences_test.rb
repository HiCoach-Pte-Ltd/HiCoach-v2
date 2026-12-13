require "test_helper"

module Series
  class OccurrencesTest < ActiveSupport::TestCase
    def chloe = recurring_series(:chloe_saturdays)
    def ravi = recurring_series(:ravi_mondays)

    test "weekly from starts_on at the series' time and length" do
      occurrences = Occurrences.new(ravi).between(t("2026-12-01 00:00"), t("2027-01-01 00:00"))
      assert_equal [ t("2026-12-14 19:00"), t("2026-12-21 19:00"), t("2026-12-28 19:00") ], occurrences.map(&:starts_at)
      assert_equal [ t("2026-12-14 20:00") ], occurrences.first(1).map(&:ends_at)
      assert_equal %w[normal normal normal], occurrences.map(&:status)
      assert_equal occurrences.map(&:starts_at), occurrences.map(&:usual_starts_at)
    end

    test "any number of weeks ahead" do
      assert_equal [ t("2028-03-06 19:00") ], Occurrences.new(ravi).between(t("2028-03-06 00:00"), t("2028-03-07 00:00")).map(&:starts_at)
    end

    test "a period shifts the occurrences it covers and the usual time comes back after it" do
      SeriesPeriod.create!(recurring_series: chloe, from_on: Date.new(2026, 12, 12), until_on: Date.new(2026, 12, 19), offset_minutes: 22 * 60)
      starts = Occurrences.new(chloe).between(t("2026-12-12 00:00"), t("2027-01-03 00:00")).map(&:starts_at)
      assert_equal [ t("2026-12-13 09:00"), t("2026-12-20 09:00"), t("2026-12-26 11:00"), t("2027-01-02 11:00") ], starts
    end

    test "a shifted occurrence keeps the usual start it is known by" do
      SeriesPeriod.create!(recurring_series: chloe, from_on: Date.new(2026, 12, 12), until_on: nil, offset_minutes: 22 * 60)
      occurrence = Occurrences.new(chloe).between(t("2027-03-01 00:00"), t("2027-03-08 00:00")).sole
      assert_equal [ t("2027-03-06 11:00"), t("2027-03-07 09:00"), t("2027-03-07 10:00"), "normal" ],
                   [ occurrence.usual_starts_at, occurrence.starts_at, occurrence.ends_at, occurrence.status ]
    end

    test "a period moved to an earlier day is found from the range it lands in" do
      SeriesPeriod.create!(recurring_series: chloe, from_on: Date.new(2027, 1, 9), until_on: nil, offset_minutes: -3 * 24 * 60)
      assert_equal [ t("2027-01-06 11:00"), t("2027-01-13 11:00") ],
                   Occurrences.new(chloe).between(t("2027-01-04 00:00"), t("2027-01-14 00:00")).map(&:starts_at)
    end

    test "the latest period wins where two cover the same week" do
      SeriesPeriod.create!(recurring_series: ravi, from_on: Date.new(2027, 1, 4), until_on: nil, offset_minutes: 24 * 60)
      travel 1.second   # the later period is the one made later
      SeriesPeriod.create!(recurring_series: ravi, from_on: Date.new(2027, 1, 18), until_on: nil, offset_minutes: 48 * 60)
      assert_equal [ t("2027-01-12 19:00"), t("2027-01-20 19:00") ],
                   Occurrences.new(ravi).between(t("2027-01-11 00:00"), t("2027-01-21 00:00")).map(&:starts_at)
    end

    test "a week change overrides the period: moved to its own time, or skipped" do
      SeriesWeek.create!(recurring_series: ravi, usual_starts_at: t("2027-01-18 19:00"), status: "moved",
                         starts_at: t("2027-01-19 07:00"), ends_at: t("2027-01-19 08:30"), reason: "coach_choice")
      occurrences = Occurrences.new(chloe).between(t("2026-12-26 00:00"), t("2026-12-27 00:00"))
      assert_equal [ [ t("2026-12-26 11:00"), "skipped" ] ], occurrences.map { [ _1.starts_at, _1.status ] }   # Daniel's holiday
      moved = Occurrences.new(ravi).between(t("2027-01-18 00:00"), t("2027-01-20 00:00")).sole
      assert_equal [ t("2027-01-18 19:00"), t("2027-01-19 07:00"), t("2027-01-19 08:30"), "moved" ],
                   [ moved.usual_starts_at, moved.starts_at, moved.ends_at, moved.status ]
    end

    test "nothing before the series starts" do
      assert_equal [ t("2026-12-16 19:00") ],
                   Occurrences.new(recurring_series(:sarah_koh_wednesdays)).between(t("2026-12-01 00:00"), t("2026-12-17 00:00")).map(&:starts_at)
    end

    test "at finds the occurrence overlapping a time, by at least a minute" do
      occurrences = Occurrences.new(ravi)
      assert_equal t("2027-01-18 19:00"), occurrences.at(t("2027-01-18 19:30"), t("2027-01-18 20:30")).starts_at
      assert_nil occurrences.at(t("2027-01-18 18:00"), t("2027-01-18 19:00"))
      assert_nil occurrences.at(t("2027-01-19 19:00"), t("2027-01-19 20:00"))
    end

    test "at finds an occurrence shifted past midnight into the next day" do
      SeriesPeriod.create!(recurring_series: ravi, from_on: Date.new(2027, 1, 18), until_on: nil, offset_minutes: 270)   # 11:30 pm
      occurrence = Occurrences.new(ravi).at(t("2027-01-19 00:00"), t("2027-01-19 00:30"))
      assert_equal [ t("2027-01-18 19:00"), t("2027-01-18 23:30") ], [ occurrence.usual_starts_at, occurrence.starts_at ]
    end

    test "the occurrence for a usual start" do
      SeriesPeriod.create!(recurring_series: chloe, from_on: Date.new(2026, 12, 12), until_on: Date.new(2026, 12, 19), offset_minutes: 22 * 60)
      assert_equal t("2026-12-20 09:00"), Occurrences.new(chloe).for_usual(t("2026-12-19 11:00")).starts_at
      assert_nil Occurrences.new(chloe).for_usual(t("2026-12-19 12:00"))   # not one of the series' usual starts
    end

    test "the lesson for an occurrence, whether it was moved or not" do
      occurrences = Occurrences.new(chloe)
      assert_equal lessons(:chloe_dec_19), occurrences.lesson_for(occurrences.for_usual(t("2026-12-19 11:00")))
      assert_nil occurrences.lesson_for(occurrences.for_usual(t("2027-01-09 11:00")))
      lessons(:chloe_jan_2).move_to!(t("2027-01-03 09:00"), t("2027-01-03 10:00"))
      assert_equal lessons(:chloe_jan_2), Occurrences.new(chloe).lesson_for(occurrences.for_usual(t("2027-01-02 11:00")))
    end
  end
end
