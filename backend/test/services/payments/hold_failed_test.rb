require "test_helper"

class PaymentsHoldFailedTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def daniel = coach_profiles(:daniel)

  def lesson(starts_at: t("2026-12-15 10:00"), **attributes)
    create_confirmed(learner: :sarah_koh, starts_at: starts_at, ends_at: starts_at + 1.hour, **attributes)
  end

  # A week of Ravi's Monday series, in February so it is clear of the sample weeks.
  def ravi_week(date)
    starts_at = t("#{date} 19:00")
    create_confirmed(learner: :ravi_nair, starts_at: starts_at, ends_at: starts_at + 1.hour,
                     recurring_series: recurring_series(:ravi_mondays), series_usual_starts_at: starts_at)
  end

  test "the lesson is cancelled, nothing is charged, and the student and the coach are told" do
    booked = lesson
    assert_difference -> { Notification.where(kind: "lesson_hold_failed").count }, 2 do
      assert_no_difference -> { PenaltyPoint.count } do
        assert_equal [ booked ], Payments::HoldFailed.new(booked, now: now).call
      end
    end
    cancellation = booked.reload.cancellation
    assert_equal "cancelled", booked.status
    assert_equal [ "failed_hold", false, now, nil ],
                 [ cancellation.reason, cancellation.charged?, cancellation.cancelled_at, cancellation.cancelled_by ]

    told = Notification.where(kind: "lesson_hold_failed", lesson: booked)
    assert_equal [ users(:sarah_koh), daniel.user ].map(&:id).sort, told.map(&:user_id).sort
    assert_equal [ "Sarah Koh", false ], told.first.data.values_at("learner_name", "series_ended")
  end

  test "the third time ends the series, and says when it was because Airwallex couldn't be reached" do
    weeks = [ "2027-02-01", "2027-02-08", "2027-02-15", "2027-02-22" ].map { ravi_week(_1) }
    2.times { |i| Payments::HoldFailed.new(weeks[i], now: now).call }
    Payments::HoldFailed.new(weeks[2], now: now, out_of_reach: true).call

    assert_equal [ [ "failed_hold", nil ], [ "failed_hold", nil ], [ "failed_hold", "out_of_reach" ], [ "series_cancelled", "out_of_reach" ] ],
                 weeks.map { _1.reload.cancellation.values_at(:reason, :detail) }
    student, coach = [ weeks[2].payer, daniel.user ].map { |user| Notification.find_by!(lesson: weeks[2], user: user, kind: "lesson_hold_failed").body }
    [ student, coach ].each { assert_match "It was the third time a payment couldn't be held, so the weekly lessons have stopped too.", _1 }
    assert_equal "This lesson was cancelled because the weekly lessons stopped: the payment couldn't be held 3 times. " \
                 "The last time, HiCoach couldn't reach the bank. Nothing is charged.", Student::LessonPage.new(weeks[3], weeks[3].payer, now: now).intro
    assert_includes Admin::LessonTimeline.new(weeks[2]).rows.map(&:what),
                    "Cancelled (the money couldn't be held on the card: Airwallex couldn't be reached)"
  end

  test "a lesson that is no longer confirmed is left alone" do
    booked = lesson(status: "cancelled")
    assert_no_difference -> { Notification.count } do
      assert_empty Payments::HoldFailed.new(booked, now: now).call
    end
    assert_nil booked.reload.cancellation
  end

  test "the third failed hold of a series ends it and cancels its later lessons" do
    series = recurring_series(:ravi_mondays)
    weeks = %w[2027-02-01 2027-02-08 2027-02-15 2027-02-22 2027-03-01].map { ravi_week(_1) }
    at = t("2027-01-27 09:00")

    Payments::HoldFailed.new(weeks[0], now: at).call
    Payments::HoldFailed.new(weeks[1], now: at + 7.days).call
    assert_equal "active", series.reload.status
    assert_equal %w[confirmed confirmed confirmed], weeks.last(3).map { _1.reload.status }

    cancelled = Payments::HoldFailed.new(weeks[2], now: at + 14.days).call
    assert_equal weeks.last(3), cancelled
    assert_equal "cancelled", series.reload.status
    assert_equal %w[failed_hold failed_hold failed_hold series_cancelled series_cancelled],
                 weeks.map { _1.reload.cancellation.reason }
    last_told = Notification.where(kind: "lesson_hold_failed", lesson: weeks[2]).first
    assert_equal true, last_told.data["series_ended"]
    assert_equal series, last_told.recurring_series
  end

  test "failed holds of the student's other lessons don't end the weekly lesson" do
    2.times do |week|
      Payments::HoldFailed.new(create_confirmed(learner: :ravi_nair, starts_at: t("2027-02-03 10:00") + week.weeks,
                                                ends_at: t("2027-02-03 11:00") + week.weeks), now: now).call
    end
    first, second = %w[2027-02-01 2027-02-08].map { ravi_week(_1) }

    assert_equal [ first ], Payments::HoldFailed.new(first, now: now).call
    assert_equal [ "active", "confirmed" ], [ recurring_series(:ravi_mondays).reload.status, second.reload.status ]
  end
end
