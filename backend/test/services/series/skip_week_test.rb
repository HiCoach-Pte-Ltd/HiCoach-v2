require "test_helper"

module Series
  class SkipWeekTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def chloe = recurring_series(:chloe_saturdays)

    test "skipping a created week cancels its lesson, not charged, credits back" do
      week = SkipWeek.call(chloe, usual_starts_at: t("2026-12-19 11:00"), reason: "taken", now: now)
      l = lessons(:chloe_dec_19).reload
      assert_equal [ "cancelled", "week_skipped", false ], [ l.status, l.cancellation.reason, l.cancellation.charged? ]
      assert_equal [ "skipped", "taken", l ], [ week.status, week.reason, week.lesson ]
      assert_equal now, l.cancellation.cancelled_at
    end

    test "the payer is told the week's time" do
      SkipWeek.call(chloe, usual_starts_at: t("2026-12-19 11:00"), reason: "taken", now: now)
      n = Notification.find_by!(user: users(:lisa), kind: "week_skipped")
      assert_equal [ lessons(:chloe_dec_19), chloe ], [ n.lesson, n.recurring_series ]
      assert_equal({ "date" => "2026-12-19", "starts_at" => "2026-12-19T11:00:00+08:00", "ends_at" => "2026-12-19T12:00:00+08:00",
                     "reason" => "taken", "usual_date" => "2026-12-19" }, n.data)
    end

    test "a week not created yet is recorded, and its shifted time is the one the payer is told" do
      SeriesPeriod.create!(recurring_series: chloe, from_on: Date.new(2027, 1, 9), until_on: nil, offset_minutes: 22 * 60)
      assert_no_difference("Cancellation.count") do
        SkipWeek.call(chloe, usual_starts_at: t("2027-01-16 11:00"), reason: "taken", now: now)
      end
      assert SeriesWeek.exists?(recurring_series: chloe, usual_starts_at: t("2027-01-16 11:00"), status: "skipped", lesson_id: nil)
      data = Notification.find_by!(kind: "week_skipped").data
      assert_equal [ "2027-01-17", "2027-01-17T09:00:00+08:00", "2027-01-16" ], data.values_at("date", "starts_at", "usual_date")
    end

    def waiting_reschedule(lesson)
      RescheduleRequest.create!(lesson: lesson, requested_by: lesson.payer, scope: "this_lesson",
                                new_starts_at: lesson.starts_at + 1.day, new_ends_at: lesson.ends_at + 1.day)
    end

    test "a cancelled lesson's waiting reschedule request lapses; an answered one stays as it was" do
      waiting = waiting_reschedule(lessons(:chloe_dec_19))
      answered = waiting_reschedule(lessons(:chloe_dec_19)).tap { _1.update!(status: "declined") }
      SkipWeek.call(chloe, usual_starts_at: t("2026-12-19 11:00"), reason: "taken", now: now)
      assert_equal [ "lapsed", "declined" ], [ waiting.reload.status, answered.reload.status ]
    end

    test "a coach holiday's skip lapses the waiting reschedule request too" do
      waiting = waiting_reschedule(lessons(:chloe_dec_19))
      holiday = CoachHoliday.create!(coach_profile: coach_profiles(:daniel), starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2026, 12, 19), set_at: now)
      SkipWeek.call(chloe, usual_starts_at: t("2026-12-19 11:00"), reason: "holiday", holiday: holiday, now: now)
      assert_equal "lapsed", waiting.reload.status
    end

    test "a coach holiday cancels the lesson as coach_holiday; tell: false leaves telling the student to the holiday" do
      holiday = CoachHoliday.create!(coach_profile: coach_profiles(:daniel), starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2026, 12, 19), set_at: now)
      week = SkipWeek.call(chloe, usual_starts_at: t("2026-12-19 11:00"), reason: "holiday", holiday: holiday, tell: false, now: now)
      c = lessons(:chloe_dec_19).reload.cancellation
      assert_equal [ "coach_holiday", holiday, users(:daniel), false ], [ c.reason, c.coach_holiday, c.cancelled_by, c.charged? ]
      assert_equal holiday, week.coach_holiday
      refute Notification.exists?(kind: "week_skipped")
    end

    test "a holiday week skipped by anyone but the holiday's own set is told to the payer" do
      holiday = CoachHoliday.create!(coach_profile: coach_profiles(:daniel), starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2026, 12, 19), set_at: now)
      SkipWeek.call(chloe, usual_starts_at: t("2026-12-19 11:00"), reason: "holiday", holiday: holiday, now: now)
      n = Notification.find_by!(user: users(:lisa), kind: "week_skipped")
      assert_equal [ "holiday", "2026-12-19" ], n.data.values_at("reason", "usual_date")
    end

    test "a coach holiday less than 24 hours before the lesson gives the coach a penalty point" do
      holiday = CoachHoliday.create!(coach_profile: coach_profiles(:daniel), starts_on: Date.new(2026, 12, 12), ends_on: Date.new(2026, 12, 12), set_at: now)
      SkipWeek.call(chloe, usual_starts_at: t("2026-12-12 11:00"), reason: "holiday", holiday: holiday, now: now)
      point = lessons(:chloe_today).reload.penalty_point
      assert_equal [ coach_profiles(:daniel), "holiday_within_24_hours", now ], [ point.coach_profile, point.reason, point.given_at ]
    end

    test "a skipped week gives no penalty point, however close" do
      assert_no_difference("PenaltyPoint.count") do
        SkipWeek.call(chloe, usual_starts_at: t("2026-12-12 11:00"), reason: "taken", now: now)
      end
    end

    test "a moved week that is skipped loses its own time" do
      SeriesWeek.create!(recurring_series: chloe, usual_starts_at: t("2027-01-16 11:00"), status: "moved",
                         starts_at: t("2027-01-17 09:00"), ends_at: t("2027-01-17 10:00"), reason: "coach_choice")
      week = SkipWeek.call(chloe, usual_starts_at: t("2027-01-16 11:00"), reason: "taken", now: now)
      assert_equal [ "skipped", "taken", nil, nil ], [ week.status, week.reason, week.starts_at, week.ends_at ]
      assert_equal "2027-01-17T09:00:00+08:00", Notification.find_by!(kind: "week_skipped").data["starts_at"]
    end

    test "skipping a week twice changes nothing the second time" do
      first = SkipWeek.call(chloe, usual_starts_at: t("2026-12-19 11:00"), reason: "taken", now: now)
      assert_no_difference([ "SeriesWeek.count", "Cancellation.count", "Notification.count" ]) do
        assert_equal first, SkipWeek.call(chloe, usual_starts_at: t("2026-12-19 11:00"), reason: "taken", now: now)
      end
    end

    test "a time that is not one of the series' weeks is refused" do
      assert_raises(ArgumentError) { SkipWeek.call(chloe, usual_starts_at: t("2026-12-19 12:00"), reason: "taken", now: now) }
    end
  end
end
