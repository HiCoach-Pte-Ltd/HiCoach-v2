require "test_helper"

# The minute two rules meet: one stops and the other starts, with nothing between them and nothing in both
# (spec, "Charging and credits", "Cancelling and rescheduling", "Payouts and earnings", "Packages"). Sarah and
# Mei, S$80 an hour. The time given is always the second itself.
class ExactMinutesTest < ActiveSupport::TestCase
  include IdsChecked
  setup do
    give_card(sarah, expiry_month: 12, expiry_year: 2026)
    mei.bank_accounts.create!(recipient_id: "ben_mei", bank: "ocbc", last4: "5678")
  end

  def mei = coach_profiles(:mei)
  def sarah = users(:sarah_koh)

  # An hour with Mei, held as it was booked.
  def lesson(from, held: true)
    starts_at = t(from)
    create_confirmed(learner: :sarah_koh, coach_profile: mei, starts_at: starts_at, ends_at: starts_at + 1.hour).tap do |booked|
      Payments::PlaceHold.new(booked, now: starts_at - 3.days).call if held
    end
  end

  def run_at(time, *jobs) = travel_to(time) { jobs.each(&:perform_now) }
  def cancel(lesson, at) = Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: at).call
  def refused(code, &) = assert_equal(code, assert_raises(Requests::Refused, &).code)

  test "a second before the lesson ends the student can still say the coach didn't show up, and it isn't charged; at its end it is charged and they can't" do
    with_payments do |fake|
      missed, taught = lesson("2026-12-15 10:00"), lesson("2026-12-16 10:00")
      NoShows::Report.new(sarah, missed, now: missed.ends_at - 1.second).call
      run_at(missed.ends_at, CardChargesJob, LapseRequestsJob)
      assert_equal [ "confirmed", [] ], [ missed.reload.status, fake.captured ]

      run_at(taught.ends_at - 1.second, CardChargesJob)
      assert_equal "confirmed", taught.reload.status
      refused("not_reportable") { NoShows::Report.new(sarah, taught, now: taught.ends_at).call }
      refused("not_reportable") { Weather::Report.new(mei, taught, stopped_at: taught.starts_at + 30.minutes, now: taught.ends_at).call }
      run_at(taught.ends_at, CardChargesJob)
      assert_equal [ "completed", [ 8000 ] ], [ taught.reload.status, fake.captured.map(&:last) ]
    end
  end

  test "24 hours before to the second: cancelling is free, and a lesson whose card holds nothing is cancelled free; a second later cancelling is charged" do
    with_payments do |fake|
      free, late, unheld = lesson("2026-12-15 10:00"), lesson("2026-12-15 12:00"), lesson("2026-12-16 10:00", held: false)
      cancel(free, free.starts_at - 24.hours)
      cancel(late, late.starts_at - 24.hours + 1.second)
      run_at(t("2026-12-14 12:01"), CardChargesJob, CardHoldsJob)
      assert_equal [ false, true ], [ free, late ].map { _1.reload.cancellation.charged? }
      assert_equal [ "released", "charged" ], [ free, late ].map { _1.card_payments.sole.status }

      fake.needs_action = true
      unheld.card_payments.destroy_all
      run_at(unheld.starts_at - 24.hours - 1.second, CardHoldsJob)
      assert_equal "confirmed", unheld.reload.status
      run_at(unheld.starts_at - 24.hours, CardHoldsJob)
      assert_equal [ "cancelled", "failed_hold", false ], [ unheld.reload.status, unheld.cancellation.reason, unheld.cancellation.charged? ]
      run_at(unheld.starts_at - 24.hours + 5.minutes, CardChargesJob, CardHoldsJob)
      assert_equal 1, fake.captured.size
    end
  end

  test "a coach whose free cancellation ends 6 hours before: a lesson whose card holds nothing is still cancelled at 24 hours" do
    mei.update!(cancellation_window_hours: 6)
    with_payments do |fake|
      unheld = lesson("2026-12-16 10:00", held: false)
      unheld.update!(cancellation_window_hours: 6)
      fake.needs_action = true
      run_at(unheld.starts_at - 24.hours - 1.second, CardHoldsJob)
      assert_equal "confirmed", unheld.reload.status
      run_at(unheld.starts_at - 24.hours, CardHoldsJob)
      assert_equal [ "cancelled", "failed_hold" ], [ unheld.reload.status, unheld.cancellation.reason ]
    end
  end

  test "Saturday's last second is paid that Sunday, Sunday's first second the Sunday after, and staff can't send either a day early" do
    with_payments do
      [ [ 5000, "2026-12-19 23:59:59" ], [ 3000, "2026-12-20 00:00:00" ] ].each do |cents, at|
        CoachEarning.create!(coach_profile: mei, amount_cents: cents, source: "package_upfront", earned_at: t("2026-12-11 09:00"))
        Coach::Withdraw.new(mei, now: t(at)).call
      end
      ready = ->(at) { Payouts::List.new(now: t(at)).ready.map { _1.withdrawal.amount_cents } & [ 5000, 3000 ] }
      assert_equal [ [], [ 5000 ], [ 5000 ] ], [ "2026-12-19 23:59:59", "2026-12-20 00:00:00", "2026-12-20 23:59:59" ].map(&ready)
      assert_equal [ 3000, 5000 ], ready.("2026-12-27 00:00:00").sort
    end
  end

  test "credit is booked with until its last day's last second, and the coach is paid for what is left from the next one, never for the hour a lesson holds" do
    package = Package.create!(coach_profile: mei, sport: sports(:tennis), hours: 2, price_cents: 16_000, payout: "per_lesson", expiry_weeks: 4)
    bought = PackagePurchase.create!(package: package, coach_profile: mei, sport: sports(:tennis), payer: sarah, hours: 2, price_cents: 16_000, expiry_weeks: 4,
                                     payout: "per_lesson", status: "paid", paid_at: t("2026-12-03 09:00"), charged_cents: 16_000)
    give_credit(sarah, 120, coach_profile: mei, package_purchase: bought, expires_on: Date.new(2026, 12, 31))
    last = lambda do |at, from|
      travel_to(t(at)) { lesson(from, held: false).tap { |booked| Credits::Settle.new(booked, now: Time.current).call } }.reload.reserved_credit_minutes
    end
    assert_equal 60, last.("2026-12-31 23:59:59", "2027-01-04 10:00")
    run_at(t("2026-12-31 23:59:59"), PackageCreditsJob)
    assert_empty bought.coach_earnings

    assert_equal 0, last.("2027-01-01 00:00:00", "2027-01-05 10:00")
    2.times { run_at(t("2027-01-01 00:00:00"), PackageCreditsJob) }
    assert_equal [ [ "package_credit_expired", bought.hour_cents ] ], bought.coach_earnings.pluck(:source, :amount_cents)

    # The hour the first lesson holds is paid when it ends, and that is all of it.
    run_at(t("2027-01-04 11:00"), PackageCreditsJob)
    with_payments { run_at(t("2027-01-04 11:01"), CardChargesJob, PackageCreditsJob) }
    assert_equal bought.coach_cents, bought.coach_earnings.sum(:amount_cents)
  end

  test "a card good until December books until the month's last second in Singapore, when it is still 31 Dec in London" do
    with_payments do
      [ [ "2026-12-31 23:59:59", true ], [ "2027-01-01 00:00:00", false ] ].each do |at, works|
        assert_equal works, !sarah.usable_card(t(at).in_time_zone("Asia/Singapore").to_date).nil?, at
        assert_equal works, !travel_to(t(at)) { sarah.usable_card }.nil?, at
      end
    end
  end

  test "a lesson over the year's last midnight is charged after it, and its money is in one month" do
    with_payments do |fake|
      late = lesson("2026-12-31 23:30")
      run_at(t("2027-01-01 00:00:00"), CardChargesJob)
      assert_empty fake.captured
      run_at(t("2027-01-01 00:30:00"), CardChargesJob)
      earned = mei.coach_earnings.find_by!(lesson: late)
      december, january = [ "2026-12-15", "2027-01-15" ].map { |day| mei.coach_earnings.where(lesson: late, earned_at: t("#{day} 09:00").all_month).sum(:amount_cents) }
      assert_equal [ 0, earned.amount_cents ], [ december, january ]
    end
  end
end
