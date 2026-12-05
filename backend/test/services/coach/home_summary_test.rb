require "test_helper"

class Coach::HomeSummaryTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def summary(at: now, for_coach: coach) = Coach::HomeSummary.new(for_coach, now: at).call

  test "this week counts the week's lesson earnings and James Wong's charged late cancellation" do
    assert_equal 40_000, summary.dig(:money, :this_week_cents)
  end

  test "a waived late cancellation still counts: the coach keeps the money" do
    cancellations(:james_wong_late).update!(waived_at: now, waived_by: users(:daniel))
    assert_equal 40_000, summary.dig(:money, :this_week_cents)
  end

  test "a lesson the coach cancelled earns nothing" do
    cancellations(:james_wong_late).update!(reason: "coach", cancelled_by: users(:daniel))
    assert_equal 32_000, summary.dig(:money, :this_week_cents)
  end

  test "a lesson that is only waiting for an answer earns nothing yet" do
    assert_equal "waiting_for_coach", lessons(:james_wu_request).status
    lessons(:james_wu_request).update!(starts_at: t("2026-12-10 18:00"), ends_at: t("2026-12-10 19:00"))
    assert_equal 40_000, summary.dig(:money, :this_week_cents)
  end

  test "this week starts Monday, Singapore time" do
    sunday_night = t("2026-12-13 23:30")
    monday = t("2026-12-14 00:30")
    assert_equal 40_000, summary(at: sunday_night).dig(:money, :this_week_cents)
    # Ravi Mon 14, Sarah Chen Thu 17 and Chloe Sat 19 are the next week's three lessons
    assert_equal 24_000, summary(at: monday).dig(:money, :this_week_cents)
  end

  test "an existing coach with nothing this week has 0, not null" do
    assert_equal 0, summary(at: t("2027-01-04 00:30")).dig(:money, :this_week_cents)
  end

  test "an early student cancellation (outside the window) still counts toward this week" do
    cancellations(:james_wong_late).update!(inside_window: false)
    assert_equal 40_000, summary.dig(:money, :this_week_cents)
  end

  test "a student-holiday cancellation outside the window is cancelled free and does not count" do
    cancellations(:james_wong_late).update!(reason: "student_holiday", inside_window: false)
    assert_equal 32_000, summary.dig(:money, :this_week_cents)
  end

  test "a student-holiday cancellation inside the window is charged and counts" do
    cancellations(:james_wong_late).update!(reason: "student_holiday", inside_window: true)
    assert_equal 40_000, summary.dig(:money, :this_week_cents)
  end

  test "a 90-minute lesson counts at its price, not the hourly rate" do
    lessons(:marcus_today).update!(ends_at: t("2026-12-12 10:30"))
    assert_equal 44_000, summary.dig(:money, :this_week_cents)
  end

  test "today lists the day's lessons in time order, Singapore day" do
    assert_equal [ "Marcus Tan", "Chloe" ], summary.dig(:today, :lessons).map { _1[:learner_name] }
    assert_equal "2026-12-12", summary.dig(:today, :date)
  end

  test "today leaves out cancelled lessons" do
    assert_not_includes summary.dig(:today, :lessons).map { _1[:learner_name] }, "James Wong"
  end

  test "a lesson late on Singapore's Saturday is still today although it is Saturday morning in UTC" do
    lessons(:marcus_today).update!(starts_at: t("2026-12-12 00:30"), ends_at: t("2026-12-12 01:30"))
    assert_equal "Marcus Tan", summary.dig(:today, :lessons).first[:learner_name]
  end

  test "withdraw by tonight 11:59 pm, paid the next day when today is Saturday" do
    assert_equal t("2026-12-12 23:59"), Time.zone.parse(summary.dig(:money, :withdraw_by))
    assert_equal "2026-12-13", summary.dig(:money, :paid_on)
    assert_equal "2026-12-12T23:59:00+08:00", summary.dig(:money, :withdraw_by)
  end

  test "on a Wednesday the withdrawal cutoff is the coming Saturday" do
    s = summary(at: t("2026-12-09 12:00"))
    assert_equal "2026-12-12T23:59:00+08:00", s.dig(:money, :withdraw_by)
    assert_equal "2026-12-13", s.dig(:money, :paid_on)
  end

  test "on a Sunday the cutoff is the Saturday six days away" do
    assert_equal "2026-12-19T23:59:00+08:00", summary(at: t("2026-12-13 09:00")).dig(:money, :withdraw_by)
  end

  test "the wallet is what was earned minus what was withdrawn" do
    assert_equal 148_600, summary.dig(:money, :wallet_cents)
  end

  test "December so far and the best earlier month" do
    assert_equal({ name: "December", so_far_cents: 248_000, best_month_cents: 324_000 }, summary[:month])
  end

  test "the month counts the whole calendar month, later lessons included, like this week does" do
    assert_equal 248_000, summary(at: t("2026-12-01 00:30")).dig(:month, :so_far_cents)
    assert_equal 248_000, summary(at: t("2026-12-31 23:30")).dig(:month, :so_far_cents)
  end

  test "November, the best earlier month, is 39 one-hour lessons and one 90-minute lesson" do
    assert_equal 324_000, summary(at: t("2026-12-12 08:45")).dig(:month, :best_month_cents)
    assert_equal 324_000, summary(at: t("2026-11-15 12:00")).dig(:month, :so_far_cents)
  end

  test "the best month is the highest earlier month, not the latest" do
    assert_equal 324_000, summary(at: t("2026-12-12 08:45")).dig(:month, :best_month_cents)
    assert_equal 24_000, summary(at: t("2026-11-01 00:30")).dig(:month, :best_month_cents), "only October is earlier"
  end

  test "requests waiting adds lesson requests, series requests and reschedule requests" do
    assert_equal 4, summary[:requests_waiting]
  end

  test "calendar_connected follows the coach's Google connection" do
    assert summary[:calendar_connected]
    users(:daniel).calendar_connections.destroy_all
    assert_not summary[:calendar_connected]
  end

  test "the coach block names the coach and has the photo" do
    assert_equal({ first_name: "Daniel", photo_url: "https://hicoach.app/images/coaches/daniel-reyes.jpg" }, summary[:coach])
  end

  test "a new coach has no money figures" do
    s = summary(for_coach: coach_profiles(:new_coach))
    assert_nil s.dig(:money, :this_week_cents)
    assert_nil s.dig(:month, :best_month_cents)
    assert_equal 0, s.dig(:money, :wallet_cents)
    assert_equal [], s.dig(:today, :lessons)
    assert_equal 0, s[:requests_waiting]
    assert_not s[:calendar_connected]
  end

  test "lesson cards carry the fields later screens need" do
    marcus, chloe = summary.dig(:today, :lessons)
    assert_equal({ id: lessons(:marcus_today).id, starts_at: "2026-12-12T09:00:00+08:00", ends_at: "2026-12-12T10:00:00+08:00",
                   learner_name: "Marcus Tan", payer_name: nil, location_name: "Farrer Park Tennis Centre",
                   private_note: "Bring the ball machine", status: "confirmed", late_cancellation: false,
                   series: nil, reschedule: nil }, marcus)
    assert_equal "Lisa Moh", chloe[:payer_name]
    assert_equal "Unit #12-04, tell the guard it's the tennis coach", chloe[:private_note]
    assert_equal({ weekday: 6 }, chloe[:series])
  end
end
