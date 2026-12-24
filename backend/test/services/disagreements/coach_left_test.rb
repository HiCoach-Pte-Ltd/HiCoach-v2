require "test_helper"

# HiCoach decides for the student about a lesson that credit paid for, and the coach has left, so nobody can use credit
# with them: what a package paid for goes back as money (M175). Sarah Koh bought Daniel's 3 hours of tennis for S$419.26:
# HiCoach's fee is S$17.10, so Daniel gets S$402.16, S$134.05 an hour, and 1 cent more with the last hour.
module Disagreements
  class CoachLeftTest < ActiveJob::TestCase
    def sarah = users(:sarah_koh)
    def daniel = coach_profiles(:daniel)
    def lesson = @lesson.reload
    # Long after every pending day, so what the wallet holds then is the whole of it.
    def wallet = Coach::Wallet.available_cents(daniel, t("2027-06-30 10:00"))
    def refunds = CardRefund.where(package_purchase: @purchase)
    def back = GiveBack.new(Lesson.find(@lesson.id), now: Time.current)
    def choices = Decide.choices(@disagreement.reload, now: Time.current).to_h(&:reverse)
    def line(side) = Page.new(lesson, side: side, viewer: side == "coach" ? daniel.user : sarah, now: Time.current).line
    def paid_line(short: false) = Student::PaymentLine.new(lesson, sarah).public_send(short ? :short : :call)
    def staff = @staff ||= users(:nina)

    setup do
      @fake = Payments::Fake.new
      Payments.gateway = @fake
      StaffMember.create!(email: "nina@hicoach.app", user: staff, approves_payouts: true)
    end
    teardown { Payments.gateway = nil }

    # Bought through Airwallex's form, as Packages::Buy takes it.
    def buy(payout: "per_lesson")
      travel_to t("2026-12-01 10:00")
      package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 3, price_cents: 41_926, payout: payout)
      run = Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: Time.current)
      intent = run.start[:intent_id]
      @fake.approve(intent)
      @purchase = run.finish(intent)
    end

    # Tue 15 Dec, 10:00 am, taught, and Sarah disagrees at noon.
    def teach(minutes: 60)
      travel_to t("2026-12-14 08:00")
      give_card(sarah)
      @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 10:00") + minutes.minutes)
      Payments::PlaceHold.new(@lesson, now: Time.current).call if Payments::PlaceHold.due?(@lesson, Time.current)
      travel_to @lesson.ends_at + 1.minute
      CardChargesJob.perform_now
      travel_to t("2026-12-15 12:30")
      @disagreement = Write.new(lesson, user: sarah, side: "student", text: "Nobody came.", now: Time.current).call
    end

    def leave(how = :off)
      if how == :removed then Admin::CoachRemovals.remove(daniel, reason: "Left", by: staff, now: Time.current)
      else Admin::AccountSwitches.off(daniel.user, reason: "Left", by: staff, now: Time.current)
      end
      daniel.reload
    end

    def decide(choice)
      travel_to t("2026-12-15 15:00")
      Decide.new(@disagreement.reload, choice: choice, decision: "The lesson didn't happen.", by: staff, now: Time.current).call
      3.times { CardRefundsJob.perform_now }
    end

    { "per_lesson" => 13_405, "upfront" => 40_216 }.each do |payout, received|
      test "#{payout}, coach switched off: S$134.05 goes back to the card once and comes off the wallet, and no credit comes back" do
        before = wallet
        buy(payout: payout)
        teach
        leave
        assert_equal "Give back 1 h (all of it): S$134.05 to Sarah's card for the credit used", choices["refunded-60"]
        assert_equal "Daniel's account is switched off, so Sarah can't book with credit you give back here. What a package paid for goes back as money " \
                     "instead: what Daniel got for it, without HiCoach's fee. It comes off Daniel's wallet.", back.no_booking_note

        decide("refunded-60")
        assert_equal [ 13_405, 0 ], @disagreement.reload.values_at(:refunded_cents, :refunded_credit_minutes)
        assert_equal [ [ @purchase.intent_id, 13_405 ] ], @fake.refunds.values.map { _1.values_at(:intent_id, :amount_cents) }
        assert_equal before + received - 13_405, wallet
        assert_empty CreditBatch.where(lesson: lesson)
        # The two hours she didn't use are as they were.
        assert_equal 120, @purchase.credit_batch.reload.left_minutes
      end
    end

    test "both sides, the lesson's page, History and staff read what went back" do
      buy
      teach
      leave
      decide("refunded-60")
      assert_equal "HiCoach looked into it. S$134.05 goes back to your card. The bank can take some days to show it.", line("student")
      assert_equal "HiCoach looked into it. S$134.05 goes back to Sarah's card and comes off your wallet.", line("coach")
      assert_equal [ "1 credit used, 2 left, S$134.05 is going back", "1 credit used, 2 left, S$134.05 going back" ], [ paid_line, paid_line(short: true) ]
      assert_empty Coach::Wallet.new(daniel, now: Time.current).call[:pending].map { _1[:line] }.grep(/S\$0 /)
      refunds.sole.update!(status: "done")
      assert_equal "HiCoach looked into it. S$134.05 went back to Sarah's card and came off your wallet.", line("coach")
      assert_equal "1 credit used, 2 left, S$134.05 went back", paid_line
      assert_includes Admin::LessonMoney.new(lesson).lines.map(&:value), "S$134.05, sent to the card"
    end

    test "half of the hour: half of its value" do
      buy
      teach
      leave
      assert_equal "Give back 30 min: S$67.02 to Sarah's card for the credit used", choices["refunded-30"]
      decide("refunded-30")
      assert_equal [ 6702 ], refunds.pluck(:amount_cents)
    end

    test "a coach HiCoach removed: the hours not used go back by the removal and this one by the decision, never more than Daniel got" do
      before = wallet
      buy
      teach
      leave(:removed)
      decide("refunded-60")
      2.times { Packages::PayBack.sweep(now: Time.current) }
      assert_equal [ 13_405, 26_811 ], refunds.pluck(:amount_cents).sort
      assert_equal [ 40_216, before ], [ refunds.sum(:amount_cents), wallet ]
    end

    test "the coach is still here: the hour comes back as credit, and Daniel keeps the pay" do
      before = wallet
      buy
      teach
      assert_equal "Give back 1 h (all of it): 1 h of credit for Sarah", choices["refunded-60"]
      decide("refunded-60")
      assert_equal [ [], before + 13_405, 60 ], [ refunds.to_a, wallet, CreditBatch.find_by!(lesson: lesson).minutes ]
    end

    test "credit nobody paid for has no price: it still comes back as credit, beside the part a package paid for" do
      buy
      give_credit(sarah, 30, source: "weather", expires_on: Date.new(2026, 12, 31))
      teach
      leave
      assert_equal "Give back 1 h (all of it): S$67.02 to Sarah's card for the credit used, and 30 min of credit for Sarah", choices["refunded-60"]
      assert_includes back.no_booking_note, "Credit nobody paid for still comes back as credit"
      decide("refunded-60")
      assert_equal [ 6702, 30 ], @disagreement.reload.values_at(:refunded_cents, :refunded_credit_minutes)
    end

    test "half on the card and half with a package: each goes back to its own payment" do
      before = wallet
      buy
      @purchase.update!(paid_back_cents: 40_216 - 6702)
      @purchase.credit_batch.update!(paid_back_minutes: 150)
      teach
      leave
      assert_equal "Give back 1 h (all of it): S$40 to Sarah's card, and S$67.02 to Sarah's card for the credit used", choices["refunded-60"]
      decide("refunded-60")
      assert_equal [ 4000, 6702 ], @fake.refunds.values.map { _1[:amount_cents] }.sort
      # Paid S$37.56 and S$67.02 for it, less S$107.02.
      assert_equal before + 3756 + 6702 - 10_702, wallet
      assert_equal "HiCoach looked into it. S$40 goes back to Sarah's card and comes off your wallet. S$67.02 goes back to Sarah's card and comes off your wallet.", line("coach")
      assert_equal "S$40, S$107.02 going back", paid_line(short: true).split(", ").last(2).join(", ")
    end

    test "while the bank has the package's money, or is asked about it, nothing goes back as money" do
      buy
      teach
      leave
      @purchase.card_disputes.create!(airwallex_id: "dst_1", stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 41_926, opened_at: Time.current, reason: "x")
      assert_equal "Give back 1 h (all of it): 1 h of credit for Sarah", choices["refunded-60"]
    end

    test "Airwallex refuses it: staff and Sarah read of the lesson, and it can be sent again" do
      buy
      teach
      leave
      @fake.refuse_refund = true
      decide("refunded-60")
      told = Notification.where(kind: "refund_failed").sole
      assert_equal [ sarah, "Your lesson on Tue 15 Dec, 10:00 am: S$134.05 couldn't be sent back to your card." ], [ told.user, told.body ]
      assert_equal "1 credit used, 2 left, S$134.05 couldn't be sent back", paid_line

      @fake.refuse_refund = false
      Payments::SendRefund.again!(refunds.sole, by: staff)
      CardRefundsJob.perform_now
      assert_equal [ 13_405 ], @fake.refunds.values.map { _1[:amount_cents] }
      @fake.refund_becomes(refunds.sole.airwallex_id, "ACCEPTED")
      CardRefundsJob.perform_now
      sent = Notification.where(kind: "refund_sent").sole
      assert_equal [ sarah, "Your lesson on Tue 15 Dec, 10:00 am: S$134.05 was sent back to your card after all. It can take a few days to show." ], [ sent.user, sent.body ]
    end

    # The bank's dispute of the whole S$419.26, or how it ended.
    def bank(status, stage: "CHARGEBACK")
      @fake.dispute_becomes("dst_1", intent_id: @purchase.intent_id, stage: stage, status: status, amount_cents: 41_926)
      Payments::Chargeback.new("dst_1", now: Time.current).call
    end
    def owed = @purchase.unpaid_charges.reload.reject(&:paid?).sum(&:amount_cents)

    test "the refund fails, then the bank takes the whole package: Sarah has the bank's money only, so owes nothing" do
      before = wallet
      buy
      teach
      leave
      @fake.refuse_refund = true
      decide("refunded-60")
      bank("REQUIRES_RESPONSE")
      assert_equal [ 0, before ], [ owed, wallet ]
      bank("LOST")
      assert_equal [ 0, before ], [ owed, wallet ]
      assert_equal "The bank gave Sarah S$419.26 of this payment back, which is all of it, so the S$134.05 isn't sent any more.",
                   Payments::Chargeback.why_no_refund(refunds.sole)
      travel 1.hour
      Payments::SendRefund.by_hand!(refunds.sole, note: "The bank paid it.", hicoach_paid_cents: 0, by: staff, now: Time.current)
      Packages::Chargeback.settle(@purchase.reload, now: Time.current)
      assert_equal 0, owed
      assert_includes Packages::Chargeback.note(@purchase.reload.card_disputes.sole),
                      "S$134.05 was already settled by hand, because the bank's money covers it (see Disagreements): check that the bank gave it to them"
    end

    test "HiCoach pays Sarah by PayNow while the bank's enquiry stays open, then the bank takes the whole package: Sarah has the hour twice, so owes it" do
      buy
      teach
      leave
      @fake.refuse_refund = true
      decide("refunded-60")
      bank("CHALLENGED", stage: "RFI")
      travel 1.hour
      Payments::SendRefund.by_hand!(refunds.sole, note: "Paid by PayNow.", hicoach_paid_cents: refunds.sole.amount_cents, by: staff, now: Time.current)
      assert_equal 0, owed
      travel 1.hour
      bank("REQUIRES_RESPONSE")
      assert_equal 13_405, owed
      assert_includes Packages::Chargeback.note(@purchase.reload.card_disputes.sole),
                      "S$134.05 was already settled by hand, and HiCoach paid it (see Disagreements): check that nobody got it twice"
      bank("WON")
      assert_equal 0, owed
    end

    test "HiCoach paid Sarah by PayNow, and staff say so only after the bank has the whole package: Sarah owes the hour from then" do
      buy
      teach
      leave
      @fake.refuse_refund = true
      decide("refunded-60")
      bank("LOST")
      travel 1.hour
      assert_equal 0, owed
      Payments::SendRefund.by_hand!(refunds.sole, note: "Paid by PayNow on Tuesday.", hicoach_paid_cents: refunds.sole.amount_cents, by: staff, now: Time.current)
      assert_equal 13_405, owed
    end

    test "HiCoach paid Sarah only S$84.05 of it by PayNow, and the bank has the whole package: she has that twice, and owes no more" do
      buy
      teach
      leave
      @fake.refuse_refund = true
      decide("refunded-60")
      bank("LOST")
      travel 1.hour
      Payments::SendRefund.by_hand!(refunds.sole, note: "Paid by PayNow.", hicoach_paid_cents: 8_405, by: staff, now: Time.current)
      assert_equal 8_405, owed
      assert_includes Packages::Chargeback.note(@purchase.reload.card_disputes.sole),
                      "S$84.05 was already settled by hand, and HiCoach paid it (see Disagreements): check that nobody got it twice; " \
                      "S$50 was already settled by hand, because the bank's money covers it (see Disagreements): check that the bank gave it to them"
    end

    # The bank takes the S$419.26 in parts (M221), each under a number of its own.
    def bank_part(id, cents, status = "LOST")
      @fake.dispute_becomes(id, intent_id: @purchase.intent_id, stage: "CHARGEBACK", status: status, amount_cents: cents)
      Payments::Chargeback.new(id, now: Time.current).call
      Payments::Chargeback.why_no_refund(refunds.sole.reload)
    end

    def refund_fails
      buy
      teach
      leave
      @fake.refuse_refund = true
      decide("refunded-60")
    end

    test "the refund fails, then the bank takes the package in two parts: with both Sarah owes nothing, and nothing more is sent" do
      refund_fails
      assert_equal "The bank gave Sarah S$200 of this payment back, so S$134.05 can't be sent from here. Settle by hand what is still Sarah's.", bank_part("dst_1", 20_000)
      assert_equal "The bank gave Sarah S$419.26 of this payment back, which is all of it, so the S$134.05 isn't sent any more.", bank_part("dst_2", 21_926)
      assert_equal [ 0, 0 ], [ owed, @purchase.credit_batch.reload.left_minutes ]
    end

    test "the same S$300 may have come twice: staff aren't told that the bank gave all of it back" do
      refund_fails
      bank_part("dst_1", 30_000)
      assert_equal "The bank gave Sarah S$300 of this payment back, so S$134.05 can't be sent from here. Settle by hand what is still Sarah's.", bank_part("dst_2", 30_000)
      assert_equal 0, owed
    end

    test "staff give her the S$134.05 by hand after the bank's first part, and then the bank takes the rest: she owes the hour" do
      refund_fails
      bank_part("dst_1", 20_000)
      travel 1.hour
      Payments::SendRefund.by_hand!(refunds.sole, note: "Paid by PayNow.", hicoach_paid_cents: refunds.sole.amount_cents, by: staff, now: Time.current)
      travel 1.day
      bank_part("dst_2", 21_926)
      assert_equal 13_405, owed
    end

    test "the bank gives S$50, HiCoach pays the other S$84.05 by hand, and then the bank takes everything: she owes the S$84.05 she has twice" do
      refund_fails
      bank_part("dst_1", 5_000)
      travel 1.hour
      assert_equal 8_405, Payments::Chargeback.still_theirs_cents(refunds.sole), "what the page fills in"
      Payments::SendRefund.by_hand!(refunds.sole, note: "Paid by PayNow.", hicoach_paid_cents: 8_405, by: staff, now: Time.current)
      assert_equal 0, owed
      travel 1.day
      bank_part("dst_2", 36_926)
      assert_equal 8_405, owed
    end

    test "staff settle it because the bank's money covers it, and then HiCoach wins that money back: staff read to pay Sarah" do
      refund_fails
      bank_part("dst_1", 41_926)
      travel 1.hour
      note = -> { Packages::Chargeback.note(@purchase.reload.card_disputes.sole).to_s }
      Payments::SendRefund.by_hand!(refunds.sole, note: "The bank's money covers it.", hicoach_paid_cents: 0, by: staff, now: Time.current)
      said = "S$134.05 was settled because the bank's money covered it, and the bank gave that back: pay Sarah"
      assert_not_includes note[], said
      bank_part("dst_1", 41_926, "WON")
      assert_includes note[], said
      refunds.sole.update!(hicoach_paid_cents: 13_405)
      assert_not_includes note[], "pay Sarah"
    end

    test "staff see that the bank's first part covers it and pay nothing, and then the bank takes the rest: she owes nothing" do
      refund_fails
      bank_part("dst_1", 20_000)
      travel 1.hour
      Payments::SendRefund.by_hand!(refunds.sole, note: "The bank's S$200 covers it.", hicoach_paid_cents: 0, by: staff, now: Time.current)
      travel 1.day
      bank_part("dst_2", 21_926)
      assert_equal 0, owed
    end

    test "one of the bank's two parts is won, staff give her the S$134.05 by hand, and the bank takes that part again: she owes the hour" do
      refund_fails
      bank_part("dst_1", 20_000)
      travel 1.minute
      bank_part("dst_2", 21_926)
      bank_part("dst_2", 21_926, "WON")
      travel 1.hour
      Payments::SendRefund.by_hand!(refunds.sole, note: "Paid by PayNow.", hicoach_paid_cents: refunds.sole.amount_cents, by: staff, now: Time.current)
      assert_equal 0, owed
      travel 1.day
      @fake.dispute_becomes("dst_2", intent_id: @purchase.intent_id, stage: "ARBITRATION", status: "LOST", amount_cents: 21_926)
      Payments::Chargeback.new("dst_2", now: Time.current).call
      assert_equal 13_405, owed
    end

    test "the bank gives the package's payment back to HiCoach: the refund that failed can be sent, and Sarah owes nothing" do
      buy
      teach
      leave
      @fake.refuse_refund = true
      decide("refunded-60")
      bank("REQUIRES_RESPONSE")
      bank("WON")
      @fake.refuse_refund = false
      Payments::SendRefund.again!(refunds.sole, by: staff)
      CardRefundsJob.perform_now
      assert_equal [ 0, [ 13_405 ] ], [ owed, @fake.refunds.values.map { _1[:amount_cents] } ]
    end

    test "the bank takes the package while the refund waits to be sent, and it then fails: Sarah owes nothing" do
      buy
      teach
      leave
      travel_to t("2026-12-15 15:00")
      Decide.new(@disagreement, choice: "refunded-60", decision: "The lesson didn't happen.", by: staff, now: Time.current).call
      bank("REQUIRES_RESPONSE")
      assert_equal 0, owed
      CardRefundsJob.perform_now
      assert_equal [ "failed", 0 ], [ refunds.sole.status, owed ]
    end

    test "Airwallex took the refund, the bank takes the package, and then the refund fails: what Sarah owed for the hour is gone" do
      buy
      teach
      leave
      travel_to t("2026-12-15 15:00")
      Decide.new(@disagreement, choice: "refunded-60", decision: "The lesson didn't happen.", by: staff, now: Time.current).call
      Payments::SendRefund.new(refunds.sole).call
      refunds.sole.update!(status: "sent")
      bank("REQUIRES_RESPONSE")
      assert_equal 13_405, owed
      @fake.refund_becomes(refunds.sole.airwallex_id, "FAILED")
      Payments::SendRefund.new(refunds.sole).call
      assert_equal [ "failed", 0 ], [ refunds.sole.status, owed ]
    end

    test "Sarah pays for the hour, and then the refund fails after all: the dispute's note says that it wasn't owed" do
      buy
      teach
      leave
      decide("refunded-60")
      refunds.sole.update!(status: "sent")
      bank("REQUIRES_RESPONSE")
      note = -> { Packages::Chargeback.note(@purchase.reload.card_disputes.sole) }
      @purchase.unpaid_charges.sole.update!(paid_at: Time.current, paid_to: "hicoach", marked_paid_by: staff)
      assert_not_includes note[], "didn't go through"
      @fake.refund_becomes(refunds.sole.airwallex_id, "FAILED")
      Payments::SendRefund.new(refunds.sole).call
      assert_includes note[], "the student paid S$134.05 for the credit used; S$134.05 given back for a lesson didn't go through, so that part wasn't owed: settle it by hand"
      bank("LOST")
      Payments::SendRefund.by_hand!(refunds.sole, note: "The bank's money covers it.", hicoach_paid_cents: 0, by: staff, now: Time.current)
      assert_includes note[], "S$134.05 given back for a lesson didn't go through, so that part wasn't owed: settle it by hand"
      refunds.sole.update!(hicoach_paid_cents: 5000)
      assert_includes note[], "S$84.05 given back for a lesson didn't go through"
      refunds.sole.update!(hicoach_paid_cents: 13_405)
      assert_not_includes note[], "didn't go through"
    end

    test "paid upfront and asked to withdraw: the withdrawal gets smaller at once, so Daniel can't take out what went back" do
      CoachEarning.where(coach_profile: daniel).delete_all
      Withdrawal.where(coach_profile: daniel).delete_all
      buy(payout: "upfront")
      teach
      asked = Coach::Withdraw.new(daniel, now: Time.current).call
      assert_equal 40_216, asked.amount_cents
      leave
      decide("refunded-60")
      assert_equal [ 26_811, 0 ], [ asked.reload.amount_cents, Coach::Wallet.available_cents(daniel, Time.current) ]
      assert_equal "HiCoach looked into it. S$134.05 goes back to Sarah's card and comes off your wallet.", line("coach")
      assert_equal "HiCoach's decision, Sarah Koh", Coach::Wallet.new(daniel, now: Time.current).call[:earnings].find { _1[:amount_cents] == -13_405 }[:title]
    end

    # Half an hour from the package, and half on a card that was refused: Sarah owes S$40.
    def half_owed
      buy
      @purchase.update!(paid_back_cents: 40_216 - 6702)
      @purchase.credit_batch.update!(paid_back_minutes: 150)
      travel_to t("2026-12-14 08:00")
      @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
      travel_to t("2026-12-15 11:01")
      CardChargesJob.perform_now
      Payments::Unpaid.record(lesson, nil, now: Time.current) unless lesson.unpaid_charge
      @disagreement = Write.new(lesson, user: sarah, side: "student", text: "Nobody came.", now: Time.current).call
      assert_equal 4000, lesson.unpaid_charge.amount_cents
    end
    def statement = Coach::IncomeStatement.new(daniel, year: 2026, now: t("2026-12-31 10:00")).then { [ _1.paid, _1.fee, _1.received ] }

    [ [ false, [ 6702 ], 6702 ], [ true, [ 3756, 6702 ], 10_702 ] ].each do |covered, taken, no_longer_paid|
      test "half with a package and half still owed, HiCoach #{'had ' if covered}paid Daniel#{' for it' if covered}: the statement takes off what was counted as paid" do
        half_owed
        Payments::Unpaid.cover(lesson.unpaid_charge, by: staff, now: Time.current) if covered
        leave
        paid = "HiCoach paid Daniel S$37.56 for this lesson, because Sarah hadn't paid. If Sarah no longer owes it, that comes off Daniel's wallet again."
        assert_equal [ (paid if covered) ], [ GiveBack.new(lesson.reload, now: Time.current).cover_note ]
        before = statement
        decide("refunded-60")
        assert_equal taken, CoachEarning.where(lesson: lesson, source: "refund").pluck(:amount_cents).map(&:-@).sort
        # What Sarah paid, HiCoach's fee, what Daniel received.
        assert_equal [ no_longer_paid, no_longer_paid - taken.sum, taken.sum ], before.zip(statement).map { _1 - _2 }
        off = " The S$37.56 HiCoach paid you comes off your wallet." if covered
        assert_includes line("coach"), "Sarah no longer owes S$40 for this lesson, so you aren't paid that.#{off}"
      end
    end

    # M175 with M232: 45 minutes of rain credit are used, so S$20 of the S$50 stays owed and nothing of the package goes back.
    test "half with a package and S$50 still owed, with 45 minutes of rain credit used: S$20 stays owed, and Daniel keeps the package's part" do
      before = wallet
      buy
      @purchase.update!(paid_back_cents: 40_216 - 6702)
      @purchase.credit_batch.update!(paid_back_minutes: 150)
      travel_to t("2026-12-14 08:00")
      give_card(sarah)
      @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"), surcharge_cents: 1000, surcharge_km: 5)
      @fake.decline_with = "insufficient_funds"
      travel_to t("2026-12-15 11:01")
      CardChargesJob.perform_now
      @fake.decline_with = nil
      CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), lesson: lesson, minutes: 45, source: "weather",
                          added_at: Time.current, expires_on: Date.new(2027, 6, 1))
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 11:15"), ends_at: t("2026-12-15 12:00"))
      travel_to t("2026-12-15 12:05")
      CardChargesJob.perform_now
      travel_to t("2026-12-15 12:30")
      @disagreement = Write.new(lesson, user: sarah, side: "student", text: "It rained.", now: Time.current).call
      leave
      assert_equal "Give back 1 h (all of it): Sarah no longer owes S$30 and still owes S$20", choices["refunded-60"]
      decide("refunded-60")
      assert_equal [ 2000, 3000 ], [ lesson.unpaid_charge.amount_cents, lesson.let_go_cents ]
      assert_equal [ {}, before + 6702 ], [ @fake.refunds, wallet ]
    end

    # M175 with M177: what the package gave back is no part of what the card paid, so it takes nothing off what the coach owes.
    { "coach" => 2000, "hicoach" => 0 }.each do |paid_by, off|
      test "half with a package, half by card, and S$20 of the card's S$40 given back by hand that #{paid_by} pays: S$#{off / 100} comes off for it" do
        before = wallet
        buy
        # Half an hour of the package is left.
        @purchase.update!(paid_back_cents: 40_216 - 6702)
        @purchase.credit_batch.update!(paid_back_minutes: 150)
        teach
        @fake.refund_in_web_app(lesson.card_payments.find_by!(status: "charged").intent_id, 2000)
        leave
        travel_to t("2026-12-15 15:00")
        Decide.new(@disagreement.reload, choice: "refunded-60", decision: "Nobody came.", by: staff, now: Time.current,
                                         by_hand_cents: 2000, by_hand_paid_by: paid_by, bought_cents: 6702).call
        2.times { CardRefundsJob.perform_now }

        assert_equal [ 2000, 2000, 6702 ], @fake.refunds.values.map { _1[:amount_cents] }.sort
        assert_equal off, @disagreement.reload.by_hand_coach_cents
        assert_equal before + 1756 - off, wallet
      end
    end

    # M140 with M175.
    test "too much went back for the package's hour: HiCoach pays Daniel the half once the refund has gone, not while it failed or the bank asks" do
      before = wallet
      buy
      teach
      leave
      @fake.refuse_refund = true
      decide("refunded-60")
      make_up = -> { MakeUp.new(@disagreement.reload, by: staff, now: Time.current).call(amount: "67.02", reason: "Half was meant.") }
      assert_includes assert_raises(Admin::Refused, &make_up).message, "That money didn't go back to the card."
      @fake.refuse_refund = false
      Payments::SendRefund.again!(refunds.sole, by: staff)
      2.times { CardRefundsJob.perform_now }
      dispute = @purchase.card_disputes.create!(airwallex_id: "dst_1", stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 41_926, opened_at: Time.current, reason: "x")
      assert_includes assert_raises(Admin::Refused, &make_up).message, "The student's bank is looking at this payment"
      dispute.destroy!
      make_up.call
      assert_equal before + 6702, wallet
      assert_equal 13_405, @fake.refunds.values.sum { _1[:amount_cents] }
    end

    # M175 with M177: what the package gave back is no part of what the card paid, so it takes nothing off what the coach owes.
    { "coach" => 2000, "hicoach" => 0 }.each do |paid_by, off|
      test "half with a package, half by card, and S$20 of the card's S$40 given back by hand that #{paid_by} pays: S$#{off / 100} comes off for it" do
        before = wallet
        buy
        # Half an hour of the package is left.
        @purchase.update!(paid_back_cents: 40_216 - 6702)
        @purchase.credit_batch.update!(paid_back_minutes: 150)
        teach
        @fake.refund_in_web_app(lesson.card_payments.find_by!(status: "charged").intent_id, 2000)
        leave
        travel_to t("2026-12-15 15:00")
        Decide.new(@disagreement.reload, choice: "refunded-60", decision: "Nobody came.", by: staff, now: Time.current,
                                         by_hand_cents: 2000, by_hand_paid_by: paid_by, bought_cents: 6702).call
        2.times { CardRefundsJob.perform_now }

        assert_equal [ 2000, 2000, 6702 ], @fake.refunds.values.map { _1[:amount_cents] }.sort
        assert_equal off, @disagreement.reload.by_hand_coach_cents
        assert_equal before + 1756 - off, wallet
      end
    end

    test "a page opened before the coach was switched off, or before the bank asked about the package, is refused, and nothing is decided" do
      buy
      teach
      old = back.bought_cents
      leave
      now = back.bought_cents
      assert_equal [ 0, 13_405 ], [ old, now ]
      press = ->(seen) { Decide.new(@disagreement.reload, choice: "refunded-60", decision: "x", by: staff, now: Time.current, bought_cents: seen).call }
      error = assert_raises(Admin::Refused) { press[old] }
      assert_equal "Nothing is decided yet. What goes back for the package's credit has changed. Choose again.", error.message
      dispute = @purchase.card_disputes.create!(airwallex_id: "dst_1", stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 41_926, opened_at: Time.current, reason: "x")
      assert_raises(Admin::Refused) { press[now] }
      assert_equal [ false, [] ], [ @disagreement.reload.decided?, refunds.to_a ]
      dispute.destroy!
      press[now]
      assert_equal 13_405, refunds.sole.amount_cents
    end

    test "the bank takes the whole package back after that: Sarah owes the hour, once, and staff aren't told to ask for it again" do
      buy
      teach
      leave
      decide("refunded-60")
      @fake.dispute_becomes("dst_1", intent_id: @purchase.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 41_926)
      Payments::Chargeback.new("dst_1", now: Time.current).call
      dispute = @purchase.card_disputes.sole
      assert_equal [ 13_405 ], @purchase.unpaid_charges.pluck(:amount_cents)
      assert_equal 26_811, dispute.credit_cents
      assert_no_match(/already refunded/, Packages::Chargeback.note(dispute))
    end
  end
end
