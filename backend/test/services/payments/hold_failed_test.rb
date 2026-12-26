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

  test "one week of a weekly lesson: whoever pays reads that the other weeks stay booked, and whether they need the card" do
    weeks = %w[2027-02-01 2027-02-08 2027-02-15 2027-02-22].map { ravi_week(_1) }
    said = lambda do |week, **data|
      Payments::HoldFailed.new(week, now: now).call
      told = Notification.find_by!(kind: "lesson_hold_failed", lesson: week, user: week.payer)
      # Worded again from its data, as the email is.
      told.update!(data: told.data.merge(data.stringify_keys), title: nil, body: nil)
      Push::Words.new(told).message.body
    end

    assert_match(/Add a card, then book again\. The other Mondays stay booked, and need a card too\.\z/, said.call(weeks[0]))
    assert_match(/You can book it again with a new card\. The other Mondays stay booked\. Add a new card so they can go ahead\.\z/, said.call(weeks[0], card_failed: true))
    [ { not_approved: true }, { out_of_reach: true }, { checking: true } ].each do |why|
      assert_match(/You can book it again\. The other Mondays stay booked\.\z/, said.call(weeks[0], card_failed: false, **why))
    end
    weeks.last(2).each { _1.update!(reserved_credit_minutes: 60) }
    assert_match(/The other Mondays stay booked\.\z/, said.call(weeks[1], card_failed: true))
    # The third ends the weekly lesson.
    assert_no_match "stay booked", said.call(weeks[2], card_failed: true)
  end

  test "the last week of a weekly lesson, and a lesson by itself, say nothing of other weeks" do
    [ ravi_week("2027-02-01"), lesson ].each do |booked|
      Payments::HoldFailed.new(booked, now: now).call
      assert_no_match "stay booked", Notification.find_by!(kind: "lesson_hold_failed", lesson: booked, user: booked.payer).body
    end
  end

  test "Airwallex out of reach never counts as one of the 3 that end a series" do
    weeks = [ "2027-02-01", "2027-02-08", "2027-02-15", "2027-02-22", "2027-03-01" ].map { ravi_week(_1) }
    2.times { |i| Payments::HoldFailed.new(weeks[i], now: now).call }
    Payments::HoldFailed.new(weeks[2], now: now, out_of_reach: true).call
    assert_equal "active", weeks[2].recurring_series.reload.status
    assert_equal "confirmed", weeks[3].reload.status
    assert_includes Admin::LessonTimeline.new(weeks[2]).rows.map(&:what),
                    "Cancelled (the money couldn't be held on the card: Airwallex couldn't be reached)"

    Payments::HoldFailed.new(weeks[3], now: now).call
    assert_equal [ "cancelled", "series_cancelled" ], [ weeks[3].recurring_series.reload.status, weeks[4].reload.cancellation.reason ]
  end

  test "a week nobody could approve while HiCoach was closed counts as one of the 3, as any other not approved" do
    weeks = [ "2027-02-01", "2027-02-08", "2027-02-15" ].map { ravi_week(_1) }
    2.times { |i| Payments::HoldFailed.new(weeks[i], now: now).call }
    weeks[1].cancellation.update!(detail: "approval_shut")
    Payments::HoldFailed.new(weeks[2], now: now).call
    assert_equal "cancelled", weeks[2].recurring_series.reload.status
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

  test "a week not approved in time counts as one of the 3" do
    weeks = [ "2027-02-01", "2027-02-08", "2027-02-15" ].map { ravi_week(_1) }
    2.times { |i| Payments::HoldFailed.new(weeks[i], now: now).call }
    weeks[1].cancellation.update!(detail: "not_approved")
    Payments::HoldFailed.new(weeks[2], now: now).call
    assert_equal "cancelled", weeks[2].recurring_series.reload.status
  end

  test "only a failed hold counts: weeks cancelled for any other reason don't end the weekly lesson" do
    starts_at = Date.new(2027, 2, 1)
    # Two of each, so that any one of them would make it 3.
    ((Cancellation::REASONS - [ "failed_hold" ]) * 2).each_with_index do |reason, i|
      week = ravi_week(starts_at + i.weeks)
      Cancellation.create!(lesson: week, reason: reason, inside_window: false, cancelled_at: now)
      week.update!(status: "cancelled")
    end
    last = ravi_week(starts_at + 40.weeks)
    assert_equal [ last ], Payments::HoldFailed.new(last, now: now).call
    assert_equal "active", last.recurring_series.reload.status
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
