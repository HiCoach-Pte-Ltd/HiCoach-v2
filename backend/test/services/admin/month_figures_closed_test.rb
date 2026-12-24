require "test_helper"
require Rails.root.join("db/migrate/20261224170000_create_money_moves")

# A month that is over stays as it was, for HiCoach's bookkeeper (Q20): what happens to its money in January counts in
# January. December is read as it ends and once more after January's event, and not a cent may differ. The two months
# together are what the coaches' wallets have and what Airwallex has.
class AdminMonthFiguresClosedTest < ActiveSupport::TestCase
  setup do
    Payments.gateway = @bank = Payments::Fake.new
    travel_to t("2026-12-08 10:00")
    CoachEarning.delete_all
    MoneyMove.delete_all
    give_card(sarah)
  end
  teardown { Payments.gateway = nil }

  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)
  def staff = @staff ||= User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [ "admin" ], password: "correct-horse").tap { StaffMember.create!(email: _1.email, user: _1, approves_payouts: true) }
  def figures(month) = Admin::MonthFigures.new(Admin::MonthFigures.month_from(month))
  def rows(month) = figures(month).parts.values.flatten.to_h { [ _1.key, _1.cents ] }

  # December's own event has happened. airwallex: what the two months leave at Airwallex, worked by hand.
  def assert_december_stays(airwallex:, january: {})
    travel_to t("2027-01-01 00:00")
    before = figures("2026-12").to_csv
    assert_equal 0, figures("2026-12").unexplained_cents
    travel_to t("2027-01-02 10:00")
    yield
    travel 1.minute
    assert_equal before, figures("2026-12").to_csv
    assert_equal 0, figures("2027-01").unexplained_cents
    january.each { |key, cents| assert_equal cents, rows("2027-01")[key], key }
    assert_equal airwallex, figures("2026-12").moved_cents + figures("2027-01").moved_cents
    assert_equal CoachEarning.sum(:amount_cents) - Payout.where(status: %w[sent paid]).sum(:amount_cents), rows("2027-01")["coaches"]
    assert_equal airwallex, figures("2026-12").own_cents + figures("2027-01").own_cents + figures("2027-01").held_cents
  end

  # Taught and charged S$80 at its end: Airwallex keeps S$3.14 of it.
  def taught(starts_at = "2026-12-10 10:00")
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t(starts_at), ends_at: t(starts_at) + 1.hour)
    Payments::PlaceHold.new(lesson, now: Time.current).call
    travel_to lesson.ends_at + 1.minute
    CardChargesJob.perform_now
    travel 1.minute
    lesson.card_payments.sole
  end

  def bank(paid, status, id: "dst_1")
    @bank.dispute_becomes(id, intent_id: paid.intent_id, stage: "CHARGEBACK", status: status, amount_cents: paid.charged_cents)
    Payments::Chargeback.new(id, now: Time.current).call
    travel 1.minute
  end

  # S$955 paid per lesson, 10 hours, by card: Airwallex keeps S$32.02 of it.
  def package
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500, expiry_weeks: 20, payout: "per_lesson")
    purchase = PackagePurchase.create!(package: package, coach_profile: daniel, sport: sports(:tennis), payer: sarah, hours: 10, price_cents: 95_500, charged_cents: 95_500,
                                       expiry_weeks: 20, payout: "per_lesson", status: "paid", paid_at: Time.current, intent_id: "int_package")
    purchase.create_credit_batch!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "package", minutes: 600, added_at: Time.current, expires_on: Date.new(2027, 4, 1))
    travel 1.minute
    purchase
  end

  def refund(payment, cents)
    CoachEarning.create!(coach_profile: daniel, lesson: payment.lesson, source: "refund", amount_cents: -cents, earned_at: Time.current)
    payment.card_refunds.create!(amount_cents: cents).tap { travel 1.minute }
  end

  test "a package's payment the bank took in December is won in January" do
    bank(bought = package, "REQUIRES_RESPONSE")
    assert_equal(-3202, figures("2026-12").own_cents)
    assert_december_stays(airwallex: 95_500 - 3202, january: { "disputed" => 95_500, "credit" => bought.coach_cents, "borne" => 95_500 - bought.coach_cents }) { bank(bought, "WON") }
  end

  test "S$40 settled by hand in December, and the bank takes all S$80 in January" do
    payment = taught
    refund(payment, 4000).update!(status: "failed", failure_reason: "no")
    CardRefund.sole.update!(settled_at: Time.current, settled_by: staff, settled_note: "Sent in the web app")
    travel 1.minute
    assert_december_stays(airwallex: 8000 - 314 - 4000 - 8000, january: { "disputed" => -8000, "by_hand" => 0, "borne" => -4000 }) { bank(payment, "REQUIRES_RESPONSE") }
  end

  test "S$40 the bank's money covered in December is the student's again when the bank gives it back in January" do
    payment = taught
    failed = refund(payment, 4000)
    failed.update!(status: "failed", failure_reason: "no")
    bank(payment, "LOST")
    travel 2.hours
    Payments::SendRefund.by_hand!(failed.reload, note: "The bank has it", hicoach_paid_cents: 0, seen: nil, by: staff, now: Time.current)
    travel 1.minute
    assert_equal [ 0, 0 ], rows("2026-12").values_at("by_hand", "waiting")
    assert_december_stays(airwallex: 8000 - 314, january: { "disputed" => 8000, "by_hand" => 0, "waiting" => 4000, "borne" => 0 }) do
      bank(payment, "WON")
      assert_predicate CardRefund.where(settled_at: nil), :exists?
    end
  end

  test "money that paid for nothing, settled by staff in December, and the lesson's payment changes in January" do
    payment = taught
    left = LeftOverPayment.create!(card_payment: create_stray(payment), amount_cents: 5000, why: LeftOverPayment::ONLY_HELD)
    travel 1.minute
    assert_equal [ 13_000, 5000 ], rows("2026-12").values_at("paid_in", "waiting")
    left.settle(by: staff)
    travel 1.minute
    assert_equal [ -5000, 0 ], rows("2026-12").values_at("by_hand", "waiting")
    assert_december_stays(airwallex: 13_000 - 314 - 215 - 5000, january: { "by_hand" => 0, "waiting" => 0 }) { left.card_payment.update!(status: "returned") }
  end

  # A payment for the same lesson that Airwallex took when nothing was owed.
  def create_stray(payment)
    payment.lesson.card_payments.create!(payer: sarah, payment_card: payment.payment_card, amount_cents: 5000, status: "released", intent_id: "int_stray", settled_at: Time.current)
  end

  test "S$80 sent back in December fails in January, and is sent again" do
    refund(taught, 8000)
    CardRefundsJob.perform_now
    travel 1.minute
    assert_equal(-8000, rows("2026-12")["refunded"])
    assert_december_stays(airwallex: -314, january: { "refunded" => 0, "waiting" => 0 }) do
      @bank.refund_becomes(@bank.refunds.keys.sole, "FAILED")
      CardRefundsJob.perform_now
      travel 1.minute
      assert_equal [ 8000, 8000 ], rows("2027-01").values_at("refunded", "waiting")
      Payments::SendRefund.again!(CardRefund.sole, by: staff)
      CardRefundsJob.perform_now
    end
  end

  test "S$80 the bank had before HiCoach kept the days is won in January, and the page says how much isn't on its own day" do
    payment = taught
    bank(payment, "REQUIRES_RESPONSE")
    # From before the day the bank took it was kept.
    CardDispute.sole.update_columns(taken_at: nil)
    MoneyMove.delete_all
    CreateMoneyMoves.new.then { |it| it.verbose = false; it.fill }
    assert_match(/S\$80 of it counts on the day it was opened/, figures("2026-12").to_csv)
    assert_december_stays(airwallex: 8000 - 314, january: { "disputed" => 8000 }) { bank(payment, "WON") }
    assert_no_match(/on the day it was opened/, figures("2027-01").to_csv)
  end

  test "the lines made for what moved before they were kept come to the same as those kept as it moves" do
    failed = refund(payment = taught, 4000)
    failed.update!(status: "failed", failure_reason: "no")
    bank(payment, "LOST")
    failed.update!(settled_at: Time.current, settled_by: staff, settled_note: "Half by hand", hicoach_paid_cents: 1500)
    left = LeftOverPayment.create!(card_payment: create_stray(payment), amount_cents: 5000, why: LeftOverPayment::ONLY_HELD)
    left.settle(by: staff)
    second = taught("2026-12-12 10:00")
    refund(second, 2000).update!(status: "done")
    @bank.dispute_becomes("dst_2", intent_id: second.intent_id, stage: "RFI", status: "ACCEPTED", amount_cents: 3000)
    Payments::Chargeback.new("dst_2", now: Time.current).call.update!(refunded_cents: 3000, refund_recorded_at: Time.current)
    package

    kept = -> { MoneyMove.group(:record_id, :kind).sum(:cents) }
    before, was = kept.call, rows("2026-12")
    assert_empty MoneyMove.missing
    assert_equal %w[by_hand covered disputed recorded refunded taken], before.keys.map(&:last).uniq.sort
    MoneyMove.delete_all
    CreateMoneyMoves.new.then { |it| it.verbose = false; it.fill }
    assert_equal before, kept.call
    assert_equal was, rows("2026-12")
  end

  test "S$80 the bank took and gave back in December, it takes again in January" do
    payment = taught
    bank(payment, "REQUIRES_RESPONSE")
    bank(payment, "WON")
    assert_equal 0, rows("2026-12")["disputed"]
    assert_december_stays(airwallex: -314, january: { "disputed" => -8000 }) { bank(payment, "REQUIRES_RESPONSE") }
  end

  test "S$80 the bank took in December it gives back in January, and takes again" do
    bank(payment = taught, "REQUIRES_RESPONSE")
    assert_december_stays(airwallex: -314, january: { "disputed" => 0, "coaches" => -388 }) do
      bank(payment, "WON")
      assert_equal 8000, rows("2027-01")["disputed"]
      bank(payment, "REQUIRES_RESPONSE")
    end
  end

  # S$76.12 of Daniel's, asked for and approved: Airwallex has the transfer, or its answer was lost.
  def withdrawn
    taught
    withdrawal = Withdrawal.create!(coach_profile: daniel, amount_cents: 7612, status: "sending", requested_at: Time.current, paid_on: Date.new(2026, 12, 13))
    withdrawal.payouts.create!(staff: staff, amount_cents: 7612, recipient_id: "ben_1", bank: "dbs", last4: "1234", request_id: SecureRandom.uuid)
  end

  def hear(payout, status)
    Payouts::Outcome.new(payout.reload, now: Time.current).from(Payments::Transfer.new(id: "tr_1", status: status, state: status.upcase, failure_reason: nil))
    travel 1.minute
  end

  test "a payout called failed in December was paid after all" do
    payout = withdrawn
    hear(payout, "sending")
    hear(payout, "failed")
    assert_equal 0, rows("2026-12")["paid_out"]
    assert_december_stays(airwallex: 8000 - 314 - 7612, january: { "paid_out" => -7612, "coaches" => 0 }) { hear(payout, "paid") }
  end

  test "a payout of December that Airwallex only answers for in January" do
    payout = withdrawn
    travel 1.minute
    assert_december_stays(airwallex: 8000 - 314 - 7612, january: { "paid_out" => -7612, "coaches" => 0 }) { hear(payout, "paid") }
  end

  test "money taken early was credit when December ended, and is the lesson's again in January" do
    travel_to t("2026-12-30 10:00")
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2027-01-04 10:00"), ends_at: t("2027-01-04 11:00"))
    intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
    @bank.approve(intent, issuer_country: "SG")
    @bank.intent_becomes(intent, "SUCCEEDED")
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: Time.current).call
    travel 1.minute
    Lessons::CancelByStudent.new(sarah, lesson.reload, scope: "this_lesson", now: Time.current).call
    travel 1.minute
    assert_equal [ 388, 7612, 0 ], rows("2026-12").values_at("fees", "credit", "waiting")
    assert_december_stays(airwallex: 8000 - 314, january: { "fees" => -388, "credit" => 0, "waiting" => 8000 }) do
      lesson.cancellation.destroy!
      lesson.reload.update!(status: "confirmed")
      assert_equal 0, PackagePurchase.count
    end
  end
end
