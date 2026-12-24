require "test_helper"

# A student disputes a card charge with their bank (spec, "Chargebacks", and "Chargebacks in the
# app", 9 Dec 2026): the dispute is recorded, and while the bank has the money it is off the coach's
# wallet.
class PaymentsChargebackTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now". Daniel's wallet then has
  # S$1,399.56 available; the lesson below adds S$76.12, so S$1,475.68.
  def now = t("2026-12-12 08:45")
  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)
  def available(at: now) = Coach::Wallet.available_cents(daniel, at)
  def wallet(at: now) = Coach::Wallet.new(daniel, now: at).call

  # Sarah Koh's lesson with Daniel on Tue 8 Dec, charged S$80 at its end. Returns the CardPayment.
  def charged_payment
    give_card(sarah)
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-08 10:00"), ends_at: t("2026-12-08 11:00"))
    Payments::PlaceHold.new(lesson, now: t("2026-12-05 10:00")).call
    payment = Payments::Charge.new(lesson, now: t("2026-12-08 11:02")).call
    lesson.update!(status: "completed")
    payment
  end

  # What Airwallex says about the dispute now, then its message arriving.
  def dispute(fake, payment, stage, status, at: now, **attributes)
    fake.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: stage, status: status, amount_cents: 8000,
                                  respond_by: t("2026-12-20 10:00"), **attributes)
    Payments::Chargeback.new("dst_1", now: at).call
  end

  def package_purchase_that_failed
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    PackagePurchase.create!(package: package, coach_profile: daniel, sport: sports(:tennis), payer: sarah, hours: 10, price_cents: 95_500,
                            expiry_weeks: 52, payout: "per_lesson", status: "failed", failure_code: "abandoned", intent_id: "int_failed")
  end

  def told(kind) = Notification.where(user: daniel.user, kind: kind)

  test "the bank only asking for information is recorded, and the wallet doesn't change" do
    with_payments do |fake|
      payment = charged_payment
      assert_equal 147_568, available

      recorded = dispute(fake, payment, "RFI", "REQUIRES_RESPONSE")
      assert_equal [ payment, "RFI", "REQUIRES_RESPONSE", 8000, "FRAUDULENT", t("2026-12-20 10:00"), now ],
                   [ recorded.card_payment, recorded.stage, recorded.status, recorded.amount_cents, recorded.reason,
                     recorded.respond_by, recorded.opened_at ]
      assert_not recorded.money_taken?
      assert_equal 147_568, available
      assert_empty recorded.coach_earnings
      assert_empty told("lesson_charge_disputed")
    end
  end

  test "a chargeback takes the disputed amount off the wallet at once, and the coach is told once" do
    with_payments do |fake|
      payment = charged_payment
      recorded = dispute(fake, payment, "CHARGEBACK", "REQUIRES_RESPONSE")
      assert recorded.money_taken?
      entry = recorded.coach_earnings.sole
      assert_equal [ -8000, "chargeback", payment.lesson, now ], [ entry.amount_cents, entry.source, entry.lesson, entry.earned_at ]
      assert_equal 139_568, available

      note = told("lesson_charge_disputed").sole
      assert_equal payment.lesson, note.lesson
      assert_equal [ 8000, "Sarah Koh" ], note.data.values_at("amount_cents", "student_name")

      # The same message again, and the dispute answered: nothing more happens.
      dispute(fake, payment, "CHARGEBACK", "REQUIRES_RESPONSE", at: now + 1.hour)
      dispute(fake, payment, "CHARGEBACK", "CHALLENGED", at: now + 2.hours)
      assert_equal 1, CardDispute.count
      assert_equal 1, recorded.coach_earnings.count
      assert_equal 1, told("lesson_charge_disputed").count
      assert_equal now, recorded.reload.opened_at

      first = wallet[:earnings].first
      assert_equal [ "Disputed payment, Sarah Koh", -8000, nil ], first.values_at(:title, :amount_cents, :available_on)
      assert_nil wallet[:owed_line]
    end
  end

  test "a dispute that is won gives the amount back, and one taken further takes it again" do
    with_payments do |fake|
      payment = charged_payment
      dispute(fake, payment, "CHARGEBACK", "REQUIRES_RESPONSE")
      recorded = dispute(fake, payment, "CHARGEBACK", "WON", at: now + 1.hour)
      assert_not recorded.money_taken?
      assert_equal [ -8000, 8000 ], recorded.coach_earnings.order(:earned_at).pluck(:amount_cents)
      assert_equal "chargeback_returned", recorded.coach_earnings.order(:earned_at).last.source
      assert_equal 147_568, available(at: now + 1.hour)
      assert_equal 8000, told("lesson_dispute_returned").sole.data["amount_cents"]
      assert_equal "Disputed payment returned, Sarah Koh", wallet(at: now + 1.hour)[:earnings].first[:title]

      dispute(fake, payment, "PRE_ARBITRATION", "PENDING_CLOSURE", at: now + 2.hours)
      assert_equal 139_568, available(at: now + 2.hours)
      dispute(fake, payment, "PRE_ARBITRATION", "LOST", at: now + 3.hours)
      assert_equal 139_568, available(at: now + 3.hours)
      assert_equal 3, recorded.coach_earnings.count
      assert_equal 2, told("lesson_charge_disputed").count
    end
  end

  test "before a chargeback nothing is taken unless the dispute is given up; a dropped one gives it back" do
    with_payments do |fake|
      payment = charged_payment
      dispute(fake, payment, "PRE_CHARGEBACK", "REQUIRES_RESPONSE")
      assert_equal 147_568, available
      dispute(fake, payment, "PRE_CHARGEBACK", "ACCEPTED")
      assert_equal 139_568, available
      dispute(fake, payment, "PRE_CHARGEBACK", "REVERSED")
      assert_equal 147_568, available
    end
  end

  test "the amount is what is disputed, never more than was charged" do
    with_payments do |fake|
      payment = charged_payment
      assert_equal 3000, dispute(fake, payment, "CHARGEBACK", "REQUIRES_RESPONSE", amount_cents: 3000).amount_cents
      assert_equal 144_568, available
      # More than the charge, or not in Singapore dollars: the whole charge.
      assert_equal 8000, dispute(fake, payment, "CHARGEBACK", "REQUIRES_RESPONSE", amount_cents: 9500).amount_cents
      assert_equal 139_568, available
      assert_equal 8000, dispute(fake, payment, "CHARGEBACK", "REQUIRES_RESPONSE", amount_cents: 5900, currency: "USD").amount_cents
    end
  end

  test "two disputes of one payment take no more than was charged, and one that is won leaves the other its part" do
    with_payments do |fake|
      payment = charged_payment
      ask = lambda do |id, status, cents|
        fake.dispute_becomes(id, intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: cents)
        Payments::Chargeback.new(id, now: now).call
        CardDispute.order(:airwallex_id).map { _1.reload.taken_cents }
      end
      assert_equal [ 5000 ], ask.("dst_1", "REQUIRES_RESPONSE", 5000)
      assert_equal [ 5000, 3000 ], ask.("dst_2", "REQUIRES_RESPONSE", 6000)
      assert_equal 139_568, available
      assert_equal [ 0, 6000 ], ask.("dst_1", "WON", 5000)
      assert_equal 141_568, available
    end
  end

  # HiCoach gave S$40 or S$80 of the S$80 back, and the bank has the payment before that refund is sent. Staff settle by hand
  # what the bank didn't give Sarah, and the dispute is won after all.
  def refund_and_dispute(fake, back:)
    StaffMember.create!(email: "nina@hicoach.app", user: users(:nina), approves_payouts: true)
    payment = charged_payment
    refund = payment.card_refunds.create!(amount_cents: back)
    daniel.coach_earnings.create!(lesson: payment.lesson, source: "refund", earned_at: now, amount_cents: -back)
    bank = ->(status, cents = 8000, id: "dst_1") do
      travel 1.hour
      fake.dispute_becomes(id, intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: cents)
      capture_error_reports(Payments::Chargeback::CameBack) { Payments::Chargeback.new(id, now: Time.current).call }.map { _1.error.message }
    end
    [ payment, refund, bank ]
  end

  # paid: how much of it staff say HiCoach paid.
  def by_hand(refund, paid)
    travel 1.hour
    Payments::SendRefund.by_hand!(refund.reload, note: "Checked at Airwallex", hicoach_paid_cents: paid, by: users(:nina), now: Time.current)
  end

  def waiting = CardRefund.waiting_for_staff.pluck(:amount_cents)

  # what the bank takes, what HiCoach gave back => what of that the bank then had
  { [ 8000, 4000 ] => 4000, [ 6000, 4000 ] => 2000, [ 8000, 8000 ] => 8000, [ 3000, 8000 ] => 3000 }.each do |(takes, back), had|
    test "the bank took #{takes} cents, a refund of #{back} is settled by hand, and the dispute is won: #{had} is on staff's list again, once" do
      travel_to now
      with_payments do |fake|
        payment, refund, bank = refund_and_dispute(fake, back: back)
        bank.("REQUIRES_RESPONSE", takes)
        CardRefundsJob.perform_now
        assert_equal "failed", refund.reload.status
        assert_empty bank.("LOST", takes)
        by_hand(refund, back - had)
        assert_empty bank.("LOST", takes)
        assert_empty waiting

        assert_equal "#{Copy.money(had)} came back from the bank after staff had settled it by hand: it is the student's. It is on the Disagreements page again.",
                     bank.("WON", takes).sole
        assert_empty bank.("WON", takes)
        assert_equal [ had ], waiting
        assert_equal back, payment.card_refunds.sum(:amount_cents)
        assert_equal 147_568 - back, available(at: Time.current)
        again = CardRefund.waiting_for_staff.sole
        assert_equal "#{Copy.money(had)} came back from the bank after staff had marked #{Copy.money(back)} as settled (\"Checked at Airwallex\"). " \
                     "It is the student's, unless they got it already", again.failure_reason

        Payments::SendRefund.again!(again, by: users(:nina))
        2.times { CardRefundsJob.perform_now }
        assert_equal [ had ], fake.refunds.values.map { _1[:amount_cents] }
        assert_empty waiting
        assert_equal 147_568 - back, available(at: Time.current)
      end
    end
  end

  test "a refund staff gave another way before the bank took the money isn't listed again when the dispute is won, also when the bank had asked before" do
    travel_to now
    with_payments do |fake|
      payment, refund, bank = refund_and_dispute(fake, back: 4000)
      fake.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "RFI", status: "EXPIRED", amount_cents: 8000)
      Payments::Chargeback.new("dst_1", now: Time.current).call
      CardRefundsJob.perform_now
      by_hand(refund, 4000)
      assert_empty bank.("LOST")
      assert_empty bank.("WON")
      assert_empty waiting
      assert refund.reload.settled_by_hand?
    end
  end

  test "staff said that HiCoach had paid the refund though the bank took the money too: it isn't listed again when the dispute is won" do
    travel_to now
    with_payments do |fake|
      payment, refund, bank = refund_and_dispute(fake, back: 4000)
      bank.("REQUIRES_RESPONSE")
      CardRefundsJob.perform_now
      bank.("LOST")
      by_hand(refund, 4000)
      assert_empty bank.("WON")
      assert_empty waiting
      assert_equal 4000, refund.reload.hicoach_paid_cents
    end
  end

  test "two disputes gave S$30 of a S$40 refund, staff gave the other S$10, and both are won one after the other: S$30 is the student's, not more" do
    travel_to now
    with_payments do |fake|
      payment, refund, bank = refund_and_dispute(fake, back: 4000)
      bank.("REQUIRES_RESPONSE", 6000)
      CardRefundsJob.perform_now
      bank.("LOST", 6000)
      bank.("LOST", 1000, id: "dst_2")
      by_hand(refund, 1000)
      assert_equal 1, bank.("WON", 1000, id: "dst_2").size
      assert_equal [ 3000 ], waiting
      assert_match(/S\$10 of the S\$30 is still Sarah's/, Payments::Chargeback.why_no_refund(CardRefund.waiting_for_staff.sole))
      assert_empty bank.("WON", 6000)
      assert_equal [ [ 1000, 3000 ], [ 3000 ], 147_568 - 4000 ], [ payment.card_refunds.pluck(:amount_cents).sort, waiting, available(at: Time.current) ]
    end
  end

  # what staff say HiCoach paid of the S$40 while the bank had all S$80 => what is the student's once the dispute is won
  { 4000 => [], 1500 => [ 2500 ] }.each do |paid, listed|
    test "HiCoach paid #{paid} of a refund of 4000 itself though the bank had the payment: a dispute won lists #{listed.first || 'nothing'} again" do
      travel_to now
      with_payments do |fake|
        payment, refund, bank = refund_and_dispute(fake, back: 4000)
        bank.("REQUIRES_RESPONSE")
        CardRefundsJob.perform_now
        bank.("LOST")
        by_hand(refund, paid)
        assert_equal listed.size, bank.("WON").size
        assert_equal [ listed, 4000, paid ], [ waiting, payment.card_refunds.sum(:amount_cents), refund.reload.hicoach_paid_cents ]
      end
    end
  end

  test "a package payment that never became a purchase: its refund is listed again too" do
    travel_to now
    with_payments do |fake|
      StaffMember.create!(email: "nina@hicoach.app", user: users(:nina), approves_payouts: true)
      purchase = package_purchase_that_failed
      refund = purchase.card_refunds.create!(amount_cents: 95_500, status: "failed", failure_reason: "Card closed")
      bank = ->(status) do
        travel 1.hour
        fake.dispute_becomes("dst_1", intent_id: purchase.intent_id, stage: "CHARGEBACK", status: status, amount_cents: 95_500)
        capture_error_reports(Payments::Chargeback::CameBack) { 2.times { Payments::Chargeback.new("dst_1", now: Time.current).call } }.size
      end
      assert_equal 0, bank.("LOST")
      by_hand(refund, 0)
      assert_equal 1, bank.("WON")
      assert_equal [ 95_500 ], waiting
    end
  end

  test "a dispute of a payment HiCoach doesn't know is left alone" do
    with_payments do |fake|
      charged_payment
      fake.dispute_becomes("dst_9", intent_id: "int_someone_elses", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
      assert_nil Payments::Chargeback.new("dst_9", now: now).call
      assert_equal 0, CardDispute.count
      assert_raises(Payments::Unavailable) { Payments::Chargeback.new("dst_unknown", now: now).call }
    end
  end

  test "it is recovered from a withdrawal not yet paid, which says so" do
    with_payments do |fake|
      payment = charged_payment
      asked = Coach::Withdraw.new(daniel, now: now).call
      assert_equal [ 147_568, 0 ], [ asked.amount_cents, available ]

      dispute(fake, payment, "CHARGEBACK", "REQUIRES_RESPONSE")
      asked.reload
      assert_equal [ 139_568, 8000 ], [ asked.amount_cents, asked.reduced_cents ]
      assert_equal 0, available
      shown = wallet
      assert_equal "To be paid on Sun 13 Dec, less S$80 for a payment a student gets back", shown[:withdrawals].first[:line]
      assert_match(/S\$80 .*off your wallet.* Your withdrawal of S\$1,475\.68 is now S\$1,395\.68\.\z/, told("lesson_charge_disputed").sole.body)
      assert_equal 139_568, shown.dig(:on_the_way, :amount_cents)
      assert_nil shown[:owed_line]
    end
  end

  test "it is recovered from a withdrawal whose payout failed" do
    with_payments do |fake|
      payment = charged_payment
      asked = Coach::Withdraw.new(daniel, now: now).call
      asked.update!(status: "failed")
      dispute(fake, payment, "CHARGEBACK", "REQUIRES_RESPONSE")
      assert_equal [ 139_568, 8000, 0 ], [ asked.reload.amount_cents, asked.reduced_cents, available ]
      assert_equal "Couldn't be paid: check your bank account, and HiCoach will send it again, less S$80 for a payment a student gets back",
                   wallet[:withdrawals].first[:line]
    end
  end

  test "the coach reads which withdrawal is smaller and which isn't paid at all" do
    with_payments do |fake|
      payment = charged_payment
      Coach::Withdraw.new(daniel, now: now).call.update!(amount_cents: 142_568)
      daniel.withdrawals.create!(amount_cents: 5000, requested_at: now + 1.minute, paid_on: Date.new(2026, 12, 13), status: "requested")
      dispute(fake, payment, "CHARGEBACK", "REQUIRES_RESPONSE")
      assert_equal [ 139_568 ], daniel.withdrawals.to_send.pluck(:amount_cents)
      assert_match(/ Your withdrawal of S\$50 isn't paid: all of it goes to this\. Your withdrawal of S\$1,425\.68 is now S\$1,395\.68\.\z/, told("lesson_charge_disputed").sole.body)
    end
  end

  # Taken before the lesson, both disputed while it had earned nothing: once it has, one look takes the money for both.
  test "two disputes that take money at once say only once that the withdrawal is smaller" do
    with_payments do |fake|
      payment = charged_payment
      payment.update!(taken_early_at: t("2026-12-05 10:00"))
      earned = CoachEarning.where(lesson: payment.lesson).map(&:attributes)
      CoachEarning.where(lesson: payment.lesson).delete_all
      [ [ "dst_1", 5000 ], [ "dst_2", 3000 ] ].each do |id, cents|
        fake.dispute_becomes(id, intent_id: payment.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: cents)
        Payments::Chargeback.new(id, now: now).call
      end
      assert_empty told("lesson_charge_disputed")

      earned.each { CoachEarning.create!(_1) }
      asked = Coach::Withdraw.new(daniel, now: now).call
      Payments::Chargeback.new("dst_1", now: now).call
      assert_equal [ 147_568 - 8000, 8000 ], [ asked.reload.amount_cents, asked.reduced_cents ]
      bodies = told("lesson_charge_disputed").map(&:body)
      assert_equal [ 1, 1 ], [ /S\$50 /, /S\$30 / ].map { |cents| bodies.grep(cents).size }
      assert_equal 2, bodies.size
      assert_equal 1, bodies.grep(/Your withdrawal of S\$1,475\.68 is now S\$1,395\.68\./).size
      assert_equal 1, bodies.grep(/withdrawal/).size
    end
  end

  test "one Airwallex is sending is left alone, and the wallet goes below zero" do
    with_payments do |fake|
      payment = charged_payment
      asked = Coach::Withdraw.new(daniel, now: now).call
      asked.update!(status: "sending")
      dispute(fake, payment, "CHARGEBACK", "REQUIRES_RESPONSE")
      assert_equal [ 147_568, 0, -8000 ], [ asked.reload.amount_cents, asked.reduced_cents, available ]
      assert_not_includes told("lesson_charge_disputed").sole.body, "withdrawal"
    end
  end

  test "two messages at once: what is written is what Airwallex says under the coach's lock, not an older answer" do
    with_payments do |fake|
      payment = charged_payment
      fake.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
      # The dispute is won, and that message is dealt with, between this message's first question to Airwallex
      # and its turn at the coach's lock.
      asked = fake.method(:dispute)
      won = lambda do
        fake.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "WON", amount_cents: 8000)
        Payments::Chargeback.new("dst_1", now: now).call
      end
      fake.define_singleton_method(:dispute) do |id|
        asked.call(id).tap do
          other, won = won, nil
          other&.call
        end
      end

      recorded = Payments::Chargeback.new("dst_1", now: now).call
      assert_equal [ "WON", false ], [ recorded.status, recorded.money_taken? ]
      assert_equal 0, CardDispute.sole.coach_earnings.sum(:amount_cents)
      assert_equal 147_568, available
    end
  end

  test "with nothing left to recover it from the wallet goes below zero and withdrawals stop" do
    with_payments do |fake|
      payment = charged_payment
      Coach::Withdraw.new(daniel, now: now).call.update!(status: "paid")
      CoachEarning.create!(coach_profile: daniel, amount_cents: 5000, source: "package_upfront", earned_at: now)
      small = Coach::Withdraw.new(daniel, now: now).call
      assert_equal 5000, small.amount_cents

      dispute(fake, payment, "CHARGEBACK", "REQUIRES_RESPONSE")
      # The S$50 withdrawal is used up and removed; S$30 is still owed.
      assert_not Withdrawal.exists?(small.id)
      assert_equal(-3000, available)
      shown = wallet
      assert_equal [ -3000, 0 ], [ shown[:available_cents], shown.dig(:withdraw, :amount_cents) ]
      assert_equal "You owe S$30 for a payment a student gets back. It comes off your next earnings, and you can withdraw again once it's cleared.",
                   shown[:owed_line]
      assert_nil shown[:on_the_way]
      error = assert_raises(Requests::Refused) { Coach::Withdraw.new(daniel, now: now).call }
      assert_equal "nothing_to_withdraw", error.code

      # The next earning makes it up.
      CoachEarning.create!(coach_profile: daniel, amount_cents: 7628, source: "package_upfront", earned_at: now)
      assert_equal 4628, available
      assert_nil wallet[:owed_line]
    end
  end

  test "an enquiry nobody answered in time is still open, and the money the bank took for want of an answer isn't" do
    payment = with_payments { charged_payment }
    [ [ "RFI", "EXPIRED", false, true ], [ "PRE_CHARGEBACK", "EXPIRED", false, true ], [ "RFI", "CHALLENGED", false, true ],
      [ "PRE_CHARGEBACK", "CHALLENGED", false, false ], [ "RFI", "REQUIRES_RESPONSE", false, false ], [ "CHARGEBACK", "CHALLENGED", false, false ],
      [ "CHARGEBACK", "EXPIRED", true, false ], [ "RFI", "REVERSED", true, false ], [ "CHARGEBACK", "LOST", true, false ] ].each do |stage, status, over, may_never_end|
      dispute = CardDispute.create!(card_payment: payment, airwallex_id: "dst_#{stage}_#{status}", stage: stage, status: status, amount_cents: 8000, opened_at: now)
      assert_equal [ over, may_never_end ], [ dispute.over?, dispute.may_never_end? ], "#{stage} #{status}"
      assert_equal [ over, !over ], [ CardDispute.over, CardDispute.still_open ].map { _1.exists?(dispute.id) }, "#{stage} #{status}"
      dispute.destroy!
    end
  end

  test "a dispute of a package payment that never became a purchase is recorded, and moves no money" do
    failed = package_purchase_that_failed
    with_payments do |fake|
      wallet = daniel.coach_earnings.count
      recorded = dispute(fake, failed, "CHARGEBACK", "REQUIRES_RESPONSE", amount_cents: 95_500)
      assert_equal [ failed, 95_500, true ], [ recorded.package_purchase, recorded.amount_cents, recorded.nothing_bought? ]
      assert_equal wallet, daniel.coach_earnings.count
      assert_empty UnpaidCharge.where(package_purchase: failed)
      assert_empty Notification.where(user: [ daniel.user, sarah ])
      assert_equal 0, Admin::Students::Page.new(sarah, now: now).spent_cents
      # Nothing of it was the coach's, so it doesn't hold their money.
      assert_not Coach::RemovedPayout.new(daniel, now: now).send(:dispute_open?)
    end
  end
end
