require "test_helper"

# M246: an hour that came back for 4 weeks because the coach cancelled (M158), and then the coach leaves HiCoach. Sarah's 3
# hours cost S$419.26: the fee is S$17.10, so S$402.16 is Daniel's, S$134.05 an hour. Daniel has been paid for all three, as
# expired or upfront, so the S$134.05 comes off his wallet and goes to Sarah's card, whether she had used the hour or not.
class KeptPaidBackTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  PAYOUTS = %w[per_lesson upfront].freeze

  setup do
    @fake = Payments::Fake.new
    Payments.gateway = @fake
    StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true)
    travel_to t("2026-11-02 10:00")
    give_card(sarah)
  end
  teardown { Payments.gateway = nil }

  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)
  def nina = users(:nina)
  def jobs = 2.times { [ CardHoldsJob, CardChargesJob, PackageCreditsJob, LapseRequestsJob, CardRefundsJob ].each(&:perform_now) }
  def book(at) = create_confirmed(learner: :sarah_koh, starts_at: t(at), ends_at: t(at) + 1.hour).reload
  def kept(lesson = @lesson) = CreditBatch.find_by(lesson: lesson, source: Credits::KEPT_SOURCE)
  def bookable = Credits.balance(payer_id: sarah.id, coach_profile_id: daniel.id, sport_id: sports(:tennis).id, now: Time.current).minutes
  # Of this package alone.
  def coach_got = CoachEarning.where(package_purchase: @purchase).sum(:amount_cents)
  def sent = @fake.refunds.values.map { _1.values_at(:intent_id, :amount_cents) }
  def owed = @purchase.unpaid_charges.reload.reject(&:paid?).sum(&:amount_cents)

  def buy(payout = "per_lesson")
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 3, price_cents: 41_926, payout: payout, expiry_weeks: 4)
    run = Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: Time.current)
    intent = run.start[:intent_id]
    @fake.approve(intent)
    @purchase = run.finish(intent)
  end

  def cancel(lesson, at:)
    travel_to t(at)
    Lessons::CancelByCoach.new(daniel, lesson, reason: "other", scope: "this_lesson", now: Time.current).call
    jobs
  end

  # The hour of a lesson booked in time, which the coach cancels after the credit's last day.
  def hour_comes_back(payout = "per_lesson")
    buy(payout)
    @lesson = book("2026-12-14 13:00")
    cancel(@lesson, at: "2026-12-12 13:00")
    assert_equal [ 60, 40_216 ], [ bookable, coach_got ]
  end

  def remove
    Admin::CoachRemovals.remove(daniel, reason: "Stopped answering students", by: nina, now: Time.current)
    jobs
  end

  def switch_off = Admin::AccountSwitches.off(daniel.user, reason: "Left", by: nina, now: Time.current)
  def switch_on = Admin::AccountSwitches.on(daniel.user, by: nina, now: Time.current)

  def dispute(status = "REQUIRES_RESPONSE")
    @fake.dispute_becomes("dst_1", intent_id: @purchase.intent_id, stage: "CHARGEBACK", status: status, amount_cents: 41_926)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    jobs
  end

  # Taught, and Sarah disagrees.
  def teach_and_disagree
    @used = book("2026-12-20 13:00")
    travel_to @used.ends_at + 1.minute
    jobs
    assert_equal [ "completed", 0 ], [ @used.reload.status, bookable ]
    travel_to @used.ends_at + 1.hour
    @disagreement = Disagreements::Write.new(@used, user: sarah, side: "student", text: "Nobody came.", now: Time.current).call
  end

  def back = Disagreements::GiveBack.new(Lesson.find(@used.id), now: Time.current)
  def decide(choice = "refunded-60")
    travel_to @used.ends_at + 2.hours
    Disagreements::Decide.new(@disagreement.reload, choice: choice, decision: "The lesson didn't happen.", by: nina, now: Time.current).call
    jobs
  end

  PAYOUTS.each do |payout|
    test "not used (#{payout}): S$134.05 goes to the card and comes off the wallet, once" do
      hour_comes_back(payout)
      plan = Admin::CoachRemovals.plan(daniel, now: Time.current)
      assert_equal [ [ [ 60, 13_405 ] ], 13_405, [] ], [ plan.rows.map { [ _1.minutes, _1.cents ] }, plan.wallet_cents, plan.left_out ]
      remove
      2.times { Packages::PayBack.call(daniel.reload, now: Time.current) }
      jobs
      assert_equal [ [ [ @purchase.intent_id, 13_405 ] ], 40_216 - 13_405, 0 ], [ sent, coach_got, bookable ]
    end

    test "used, and HiCoach decides for the student (#{payout}): S$134.05 goes to the card and comes off the wallet, once" do
      hour_comes_back(payout)
      teach_and_disagree
      switch_off
      assert_equal "Give back 1 h (all of it): S$134.05 to Sarah's card for the credit used",
                   Disagreements::Decide.choices(@disagreement.reload, now: Time.current).to_h.invert["refunded-60"]
      before = Coach::Wallet.available_cents(daniel, @used.ends_at + 2.hours)
      decide
      # Daniel has the money already, so it doesn't wait for the lesson's 48 hours.
      assert_equal before - 13_405, Coach::Wallet.available_cents(daniel, Time.current)
      remove
      assert_equal [ [ [ @purchase.intent_id, 13_405 ] ], 40_216 - 13_405, 0 ], [ sent, coach_got, bookable ]
      assert_nil CreditBatch.find_by(lesson: @used)
    end
  end

  test "Sarah is told of the money, and no page says any more that the hour is there or gone" do
    hour_comes_back
    remove
    assert_equal "Daniel is no longer on HiCoach, so your 1 h of tennis credit with Daniel can't be used. S$134.05 is going back to the card " \
                 "you paid with: what that credit was worth, without HiCoach's fee. It can take a few days to show.",
                 Notification.find_by!(user: sarah, kind: "package_paid_back").body
    lesson = Lesson.find(@lesson.id)
    assert_no_match(/can't be used|comes back|come back/, Student::LessonPage.new(lesson, sarah, now: Time.current).intro)
    assert_equal "1 credit refunded, 1 left", Coach::LessonDetails.new(daniel, lesson, now: Time.current).call[:payment][:line]
    assert_equal "1 credit refunded, 1 left", Student::PaymentLine.new(lesson, sarah).call
  end

  test "booked again: the removal cancels that lesson and pays the hour back, also after the 4 weeks" do
    hour_comes_back
    travel_to t("2027-01-09 12:00")
    again = book("2027-01-20 13:00")
    assert_equal 60, again.reserved_credit_minutes
    travel_to t("2027-01-12 12:00")
    remove
    assert_equal [ "cancelled", [ 13_405 ], 40_216 - 13_405 ], [ again.reload.status, sent.map(&:last), coach_got ]
  end

  test "the 4 weeks were over before the coach left: the hour is gone, and no money moves" do
    hour_comes_back
    travel_to t("2027-01-10 12:00")
    remove
    assert_equal [ [], 40_216 ], [ sent, coach_got ]
  end

  test "half of the hour used: only the other half goes back by the removal" do
    hour_comes_back
    half = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-20 13:00"), ends_at: t("2026-12-20 13:30"))
    travel_to half.ends_at + 1.minute
    jobs
    remove
    assert_equal [ [ 6_702 ], 40_216 - 6_702 ], [ sent.map(&:last), coach_got ]
  end

  test "only switched off: the hour stays credit" do
    hour_comes_back
    switch_off
    jobs
    assert_equal [ [], 40_216, 60 ], [ sent, coach_got, bookable ]
  end

  # Half of the hour is credit for weather that had expired too.
  def half_nobody_paid_for
    buy
    @lesson = book("2026-12-14 13:00")
    CreditUse.where(lesson: @lesson).sole.update!(minutes: 30)
    give_credit(sarah, 30, source: "weather", expires_on: Date.new(2026, 12, 1)).credit_uses.create!(lesson: @lesson, minutes: 30, status: "reserved")
    cancel(@lesson, at: "2026-12-12 13:00")
    assert_equal 60, bookable
  end

  test "credit nobody paid for has no price: staff find it on the coach's page, and only the paid half goes back" do
    half_nobody_paid_for
    remove
    assert_equal [ [ 6_702 ], 40_216 - 6_702 ], [ sent.map(&:last), coach_got ]
    assert_includes Student::LessonPage.new(Lesson.find(@lesson.id), sarah, now: Time.current).intro, "Your 30 min of credit for the lesson can't be used"
    assert_equal [ 30 ], Packages::PayBack.left_out(daniel, now: Time.current).map(&:last)
  end

  test "the same, used: the paid half goes back as money, and the other half as credit" do
    half_nobody_paid_for
    teach_and_disagree
    switch_off
    decide
    assert_equal [ [ 6_702 ], 40_216 - 6_702, 30 ], [ sent.map(&:last), coach_got, CreditBatch.find_by!(lesson: @used).minutes ]
  end

  test "the bank took the package's money back before: no money for the hour" do
    hour_comes_back
    dispute("LOST")
    remove
    assert_equal [ [], 40_216, 0 ], [ sent, coach_got, bookable ]
  end

  test "the bank has the money when the coach is removed, and HiCoach wins: the hour goes back then, once" do
    hour_comes_back
    dispute
    remove
    assert_empty sent
    2.times { dispute("WON") }
    assert_equal [ [ 13_405 ], 40_216 - 13_405, 0 ], [ sent.map(&:last), coach_got, bookable ]
  end

  test "paid back, and then the bank takes the package's money and gives it back: the hour doesn't come a second time" do
    hour_comes_back
    remove
    dispute
    assert_includes Packages::Chargeback.note(CardDispute.last), "S$134.05 of this payment was already refunded to the card"
    2.times { dispute("WON") }
    assert_equal [ [ 13_405 ], 40_216 - 13_405, 0 ], [ sent.map(&:last), coach_got, bookable ]
  end

  test "used, the bank has the money when HiCoach decides: the hour comes back as credit, for staff to settle" do
    hour_comes_back
    teach_and_disagree
    dispute
    switch_off
    decide
    assert_equal [ [], 40_216, 60 ], [ sent, coach_got, CreditBatch.find_by!(lesson: @used).minutes ]
  end

  test "upfront: the hour that came back is used, the last of the three, and then the bank takes the package's money: she owes for all she used" do
    buy("upfront")
    2.times { |day| book("2026-11-1#{day} 13:00") }
    @lesson = book("2026-12-14 13:00")
    cancel(@lesson, at: "2026-12-12 13:00")
    book("2026-12-20 13:00")
    travel_to t("2026-12-20 14:01")
    jobs
    dispute
    assert_equal 40_216, owed
  end

  test "used and paid back, and then the bank takes the package's money: she has the hour twice, so owes it" do
    hour_comes_back
    teach_and_disagree
    switch_off
    decide
    dispute("LOST")
    assert_equal [ 13_405, [ 13_405 ] ], [ owed, sent.map(&:last) ]
  end

  test "paid back, and then the coach is back and the first lesson is on again: the card pays it, not the hour a second time" do
    hour_comes_back
    remove
    switch_on
    lesson = Lesson.find(@lesson.id)
    lesson.cancellation.destroy!
    lesson.reload.update!(status: "confirmed")
    assert_equal [ 0, 60, 0 ], [ lesson.reload.reserved_credit_minutes, kept.money_back_minutes, bookable ]
  end

  test "the lesson was paid with an hour that came back and one of a package still open: each goes back for what it was worth" do
    hour_comes_back
    first = @purchase
    buy
    CreditBatch.find_by!(package_purchase: @purchase).update!(expires_on: Date.new(2027, 6, 1))
    @used = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-20 13:00"), ends_at: t("2026-12-20 15:00")).reload
    travel_to @used.ends_at + 1.minute
    jobs
    travel_to @used.ends_at + 1.hour
    @disagreement = Disagreements::Write.new(@used.reload, user: sarah, side: "student", text: "Nobody came.", now: Time.current).call
    switch_off
    decide("refunded-120")
    assert_equal [ [ first.intent_id, 13_405 ], [ @purchase.intent_id, 13_405 ] ].sort, sent.sort
    assert_equal 0, coach_got
  end
end
