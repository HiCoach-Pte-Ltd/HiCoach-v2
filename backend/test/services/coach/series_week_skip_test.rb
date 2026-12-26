require "test_helper"

module Coach
  class SeriesWeekSkipTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def ravi = recurring_series(:ravi_mondays)
    def chloe = recurring_series(:chloe_saturdays)

    def skip(series, date, at: now)
      SeriesWeekSkip.new(coach, series, date: date, now: at).call
    end

    def refusal(series, date, at: now)
      assert_raises(::Requests::Refused) { skip(series, date, at: at) }
    end

    test "the answer names the lesson's date and who is told" do
      assert_equal({ date: "2027-01-18", dates: [ "2027-01-18" ], line: "Ravi Nair's Mon 18 Jan lesson is skipped. Ravi Nair is told and can pick another time for that week." },
                   skip(ravi, "2027-01-18"))
      assert_equal "Chloe's Sat 19 Dec lesson is skipped. Lisa Moh is told and can pick another time for that week.", skip(chloe, "2026-12-19")[:line]
    end

    test "several weeks at once: each is skipped, the payer is told of each, and one line names them all" do
      result = nil
      assert_difference(-> { Notification.where(kind: "week_skipped").count }, 3) do
        result = SeriesWeekSkip.new(coach, ravi, dates: %w[2027-01-25 2027-01-18 2027-02-01 2027-01-18], now: now).call
      end
      assert_equal %w[2027-01-18 2027-01-25 2027-02-01], result[:dates]
      assert_equal "Ravi Nair's Mon 18 Jan, Mon 25 Jan and Mon 1 Feb lessons are skipped. " \
                   "Ravi Nair is told and can pick another time for each of those weeks.", result[:line]
      assert_equal 3, SeriesWeek.where(recurring_series: ravi, status: "skipped", reason: "coach").count
    end

    test "52 weeks can be skipped at once, and not 53" do
      skip = ->(weeks) { SeriesWeekSkip.new(coach, ravi, dates: (0...weeks).map { (Date.new(2027, 1, 18) + _1.weeks).iso8601 }, now: now).call }
      assert_equal "invalid_date", assert_raises(::Requests::Refused) { skip.(53) }.code
      assert_equal 52, skip.(52)[:dates].size
    end

    test "several weeks: one that can't be skipped refuses them all, and nothing changes" do
      skip(ravi, "2027-01-25")
      assert_no_difference(%w[SeriesWeek.count Notification.count]) do
        error = assert_raises(::Requests::Refused) { SeriesWeekSkip.new(coach, ravi, dates: %w[2027-01-18 2027-01-25], now: now).call }
        assert_equal "not_skippable", error.code
        error = assert_raises(::Requests::Refused) { SeriesWeekSkip.new(coach, ravi, dates: %w[2027-01-18 2027-01-19], now: now).call }
        assert_equal "invalid_date", error.code
      end
      assert_equal "invalid_date", assert_raises(::Requests::Refused) { SeriesWeekSkip.new(coach, ravi, dates: [], now: now).call }.code
    end

    test "a week shifted by a period is named by the date it now falls on" do
      SeriesPeriod.create!(recurring_series: ravi, from_on: Date.new(2027, 1, 4), until_on: nil, offset_minutes: 24 * 60)
      assert_equal "Ravi Nair's Tue 19 Jan lesson is skipped. Ravi Nair is told and can pick another time for that week.", skip(ravi, "2027-01-18")[:line]
    end

    test "test_skip_beyond_created_weeks_frees_the_hold" do
      assert_equal ravi, Series::Holds.holder(coach, t("2027-01-18 19:00"), t("2027-01-18 20:00"))
      skip(ravi, "2027-01-18")
      assert_nil Series::Holds.holder(coach, t("2027-01-18 19:00"), t("2027-01-18 20:00"))
      assert SeriesWeek.exists?(recurring_series: ravi, usual_starts_at: t("2027-01-18 19:00"), status: "skipped", reason: "coach")
      Series::Extend.new(ravi, now: t("2026-12-25 03:17")).call
      refute Lesson.exists?(recurring_series: ravi, series_usual_starts_at: t("2027-01-18 19:00"))
    end

    test "test_skip_created_week_cancels_lesson" do
      skip(ravi, "2026-12-21")
      l = lessons(:ravi_nair_dec_21).reload
      assert_equal [ "cancelled", "week_skipped", false ], [ l.status, l.cancellation.reason, l.cancellation.charged? ]
      assert_nil l.penalty_point   # more than 24 hours away
      assert_equal coach.user, LessonEvent.for(l).find_by!(kind: "cancelled").user, "the history says who skipped it"
      assert_equal [ "coach", "You skipped this week. Ravi isn't charged." ],
                   LessonDetails.new(coach, l, now: now).call[:cancellation].values_at(:cancelled_by, :reason_line)
    end

    test "test_skip_within_24_hours_gives_a_point" do
      said = skip(chloe, "2026-12-12")[:line]
      assert said.end_with?("can pick another time for that week. You got 1 penalty point."), said
      point = lessons(:chloe_today).reload.penalty_point
      assert_equal [ coach, "cancelled_within_24_hours", now ], [ point.coach_profile, point.reason, point.given_at ]
    end

    test "the payer is told the week's time" do
      skip(chloe, "2026-12-19")
      n = Notification.find_by!(user: users(:lisa), kind: "week_skipped")
      assert_equal [ chloe, "2026-12-19T11:00:00+08:00", "coach", "2026-12-19" ],
                   [ n.recurring_series, n.data["starts_at"], n.data["reason"], n.data["usual_date"] ]
    end

    test "test_second_call_changes_nothing" do
      skip(chloe, "2026-12-12")
      assert_no_difference([ "SeriesWeek.count", "Cancellation.count", "PenaltyPoint.count", "Notification.count" ]) do
        assert_equal "not_skippable", refusal(chloe, "2026-12-12").code
      end
    end

    test "a week that has started or passed can't be skipped" do
      assert_equal "not_skippable", refusal(chloe, "2026-12-12", at: t("2026-12-12 11:00")).code
      assert_equal "not_skippable", refusal(chloe, "2026-12-05").code
    end

    test "a week skipped already, or whose lesson is cancelled, can't be skipped" do
      assert_equal "not_skippable", refusal(chloe, "2026-12-26").code   # Daniel's holiday
      lessons(:ravi_nair_dec_28).update!(status: "cancelled")
      assert_equal "not_skippable", refusal(ravi, "2026-12-28").code
    end

    test "a series that is not active has no week to skip" do
      assert_equal "not_skippable", refusal(recurring_series(:sarah_koh_wednesdays), "2026-12-23").code
      ravi.update!(status: "cancelled")
      assert_equal "not_skippable", refusal(ravi, "2027-01-18").code
    end

    test "a date that is not one of the series' weeks is refused as invalid" do
      [ "2027-01-19", "2026-12-07", "18 Jan", "2027-02-30", "" ].each do |date|
        r = refusal(ravi, date)
        assert_equal [ "invalid_date", 422 ], [ r.code, r.http_status ], date
      end
    end

    test "refusals have their sentences" do
      assert_equal "That week can't be skipped: it has started, it's already skipped, its lesson is cancelled, or the weekly lesson isn't running.",
                   refusal(chloe, "2026-12-05").message
      assert_equal Copy.refusal("invalid_date"), refusal(ravi, "2027-01-19").message
    end
  end
end
