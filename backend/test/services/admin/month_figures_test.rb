require "test_helper"

# HiCoach's own figures for a month (Q20). Sums worked by hand: S$80 is S$3.88 for HiCoach (3.6% and S$1) and S$76.12 for the
# coach, and Airwallex keeps S$3.14 of it (3.3% and S$0.50).
class AdminMonthFiguresTest < ActiveSupport::TestCase
  setup do
    Payments.gateway = @bank = Payments::Fake.new
    travel_to t("2026-12-08 10:00")
    # Only this test's money: the sample world has earnings that no payment stands behind.
    CoachEarning.delete_all
    give_card(sarah)
  end
  teardown { Payments.gateway = nil }

  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)
  def staff = @staff ||= User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [ "admin" ], password: "correct-horse").tap { StaffMember.create!(email: _1.email, user: _1, approves_payouts: true) }

  def figures(month = "2026-12") = Admin::MonthFigures.new(Admin::MonthFigures.month_from(month))
  # Each figure that isn't 0, and that the parts agree.
  def read(month = "2026-12")
    figures(month).then do |it|
      assert_equal 0, it.unexplained_cents
      it.parts.values.map { |rows| rows.reject { _1.cents.zero? }.to_h { [ _1.key.to_sym, _1.cents ] } }
    end
  end

  # The file's rows, without the headings.
  def file = figures.to_csv.split("\r\n").drop(1).map { JSON.parse("[#{_1}]") }

  # Taught and charged S$80 at its end.
  def taught(starts_at = "2026-12-10 10:00")
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t(starts_at), ends_at: t(starts_at) + 1.hour)
    Payments::PlaceHold.new(lesson, now: Time.current).call
    travel_to lesson.ends_at + 1.minute
    CardChargesJob.perform_now
    travel 1.minute
    lesson.reload
  end

  test "a month with nothing is all 0" do
    assert_equal [ {}, {}, {} ], read
  end

  test "a lesson of S$80: the fee, Airwallex's cost, and the coach's money; the next month still holds it" do
    taught
    assert_equal [ { fees: 388, airwallex_cost: -314 }, { paid_in: 8000, moved_cost: -314 }, { coaches: 7612 } ], read
    assert_equal [ 74, 7686, 7612 ], figures.then { [ _1.own_cents, _1.moved_cents, _1.held_cents ] }
    travel_to t("2027-01-05 10:00")
    assert_equal [ {}, {}, { coaches: 7612 } ], read("2027-01")
  end

  test "S$40 sent back in the next month waits until Airwallex has it, and comes off the coach" do
    lesson = taught("2026-12-31 10:00")
    dispute = Disagreements::Write.new(lesson, user: sarah, side: "student", text: "Half the time.", now: Time.current).call
    travel_to t("2027-01-01 09:00")
    Disagreements::Decide.new(dispute, choice: "refunded-30", decision: "Yes.", by: staff, now: Time.current).call
    travel 1.minute
    assert_equal [ {}, {}, { coaches: 3612, waiting: 4000 } ], read("2027-01")
    CardRefundsJob.perform_now
    travel 1.minute
    assert_equal [ {}, { refunded: -4000 }, { coaches: 3612 } ], read("2027-01")
    # It fails: the money is back at Airwallex, and still the student's.
    @bank.refund_becomes(@bank.refunds.keys.sole, "FAILED")
    CardRefundsJob.perform_now
    travel 1.minute
    assert_equal [ {}, {}, { coaches: 3612, waiting: 4000 } ], read("2027-01")
    assert_equal({ coaches: 7612 }, read("2026-12").last)
  end

  test "the bank takes S$80 in one month and gives it back in the next" do
    payment = taught("2026-12-30 10:00").card_payments.sole
    bank = ->(status) do
      @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: 8000)
      Payments::Chargeback.new("dst_1", now: Time.current).call
      travel 1.minute
    end
    bank.("REQUIRES_RESPONSE")
    assert_equal [ { fees: 388, airwallex_cost: -314 }, { paid_in: 8000, disputed: -8000, moved_cost: -314 }, { coaches: -388 } ], read
    travel_to t("2027-01-20 10:00")
    bank.("WON")
    assert_equal [ {}, { disputed: 8000 }, { coaches: 7612 } ], read("2027-01")
    assert_equal({ coaches: -388 }, read("2026-12").last)
  end

  test "HiCoach pays the coach for a student who hasn't paid, and has it back when they pay by PayNow" do
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    @bank.decline_with = "do_not_honor"
    travel_to lesson.ends_at + 1.minute
    CardChargesJob.perform_now
    Payments::Unpaid.cover(lesson.reload.unpaid_charge, by: staff, now: Time.current)
    travel 1.minute
    assert_equal [ { covered: -7612 }, {}, { coaches: 7612 } ], read
    Payments::Unpaid.mark_paid(lesson.unpaid_charge, to: "hicoach", by: staff, now: Time.current)
    travel 1.minute
    assert_equal [ { fees: 388 }, {}, { coaches: 7612 } ], read
    assert_equal 8000, figures.outside_cents

    # The file alone adds up: what came in, also outside Airwallex, is what HiCoach earned and what it holds.
    earned, moved, held, outside = file.group_by { _1[1] }.values.map { |rows| rows.sum { (_1[3].to_d * 100).to_i } }
    assert_equal [ figures.own_cents, figures.moved_cents, figures.held_cents, 8000 ], [ earned, moved, held, outside ]
    assert_equal moved + outside, earned + held
  end

  test "a package paid per lesson: its fee at once, and the coach's part is unused credit until a lesson uses it" do
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 5, price_cents: 35_000, expiry_weeks: 20, payout: "per_lesson")
    purchase = PackagePurchase.create!(package: package, coach_profile: daniel, sport: sports(:tennis), payer: sarah, hours: 5, price_cents: 35_000, charged_cents: 35_000,
                                       expiry_weeks: 20, payout: "per_lesson", status: "paid", paid_at: Time.current, intent_id: "int_package")
    purchase.create_credit_batch!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "package", minutes: 300, added_at: Time.current, expires_on: Date.new(2027, 4, 1))
    travel 1.minute
    # 3.6% of S$350, S$0.50 and S$0.50 an hour.
    fees, cost = 1260 + 50 + 250, 1155 + 50
    assert_equal [ { fees: fees, airwallex_cost: -cost }, { paid_in: 35_000, moved_cost: -cost }, { credit: 35_000 - fees } ], read
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    Credits::Settle.new(lesson, now: Time.current).call
    travel_to lesson.ends_at + 1.minute
    lesson.update!(status: "completed")
    Credits::Settle.new(lesson, now: Time.current).call
    travel 1.minute
    hour = (35_000 - fees) / 5
    assert_equal({ coaches: hour, credit: 35_000 - fees - hour }, read.last)
  end

  # S$40 to go back to the student of a lesson of S$80, off the coach, that Airwallex didn't send.
  def failed_refund(payment)
    CoachEarning.create!(coach_profile: daniel, lesson: payment.lesson, source: "refund", amount_cents: -4000, earned_at: Time.current)
    payment.card_refunds.create!(amount_cents: 4000, status: "failed", failure_reason: "no").tap { travel 1.minute }
  end

  def settle_by_hand(refund)
    refund.update!(settled_at: Time.current, settled_by: staff, settled_note: "Sent in the web app")
    travel 1.minute
  end

  # The bank takes all S$80: only S$40 of it is left to come off the coach.
  def bank_takes(payment)
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: 8000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    travel 1.minute
  end

  test "a refund staff settled by hand counts as sent back, and HiCoach bears it when the bank takes the payment after that" do
    refund = failed_refund(payment = taught.card_payments.sole)
    assert_equal({ coaches: 3612, waiting: 4000 }, read.last)
    settle_by_hand(refund)
    assert_equal [ { paid_in: 8000, by_hand: -4000, moved_cost: -314 }, { coaches: 3612 } ], read.last(2)
    bank_takes(payment)
    assert_equal [ { fees: 388, airwallex_cost: -314, borne: -4000 }, { paid_in: 8000, by_hand: -4000, disputed: -8000, moved_cost: -314 }, { coaches: -388 } ], read
  end

  test "a refund the bank had given back before staff settled it doesn't count as sent by hand" do
    refund = failed_refund(payment = taught.card_payments.sole)
    bank_takes(payment)
    settle_by_hand(refund)
    assert_equal [ { fees: 388, airwallex_cost: -314 }, { paid_in: 8000, disputed: -8000, moved_cost: -314 }, { coaches: -388 } ], read
  end

  test "HiCoach's own promo code costs HiCoach what the coach is paid for it" do
    lesson = taught
    CoachEarning.create!(coach_profile: daniel, lesson: lesson, source: "promo_code", amount_cents: 1000, earned_at: Time.current)
    travel 1.minute
    assert_equal [ { fees: 388, airwallex_cost: -314, promo_codes: -1000 }, { paid_in: 8000, moved_cost: -314 }, { coaches: 8612 } ], read
  end

  test "the file has one figure a row, and a figure taken off isn't in it" do
    taught
    travel_to t("2027-01-05 10:00")
    assert figures.to_csv.start_with?("\uFEFF\"Month\",\"Part\",\"Figure\",\"S$\",\"Note\"\r\n")
    rows = file
    assert_includes rows.map { _1.first(4) }, [ "2026-12", "What HiCoach earned", "Fees HiCoach earned", "3.88" ]
    assert_includes rows.map { _1.first(4) }, [ "2026-12", "Held for others at the month's end", "Coaches' money", "76.12" ]
    figures.then do |it|
      it.own.map! { _1.key == "promo_codes" ? _1.with(shown: false) : _1 }
      assert_not_includes it.to_csv, "promo codes"
      assert_equal 74, it.own_cents
    end
  end
end
