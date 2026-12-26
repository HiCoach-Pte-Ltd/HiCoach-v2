require "test_helper"

# A student disputes a package's payment with their bank (spec, "Chargebacks", Joshua, 21 Dec 2026): the coach
# pays back the credit not yet used, that credit is taken from the student, and the student owes for the credit
# they used. Sarah Koh bought Daniel's 10 hours of tennis for S$955 on Tue 1 Dec 2026: the fee is S$39.88,
# leaving S$915.12, so an hour of the credit is worth S$91.51 and the 2 cents the rounding leaves go with the
# last of it. Her bank's messages arrive from Sat 12 Dec.
module Packages
  class ChargebackTest < ActiveJob::TestCase
    def now = t("2026-12-12 08:45")
    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)
    def tennis = sports(:tennis)

    setup do
      @fake = Payments::Fake.new
      Payments.gateway = @fake
    end
    teardown { Payments.gateway = nil }

    # Bought through Airwallex's form, as Packages::Buy takes it.
    def buy(payout: "per_lesson", at: "2026-12-01 10:00", **package)
      travel_to t(at)
      package = Package.create!({ coach_profile: daniel, sport: tennis, hours: 10, price_cents: 95_500, payout: payout }.merge(package))
      run = Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: Time.current)
      intent_id = run.start[:intent_id]
      @fake.approve(intent_id)
      run.finish(intent_id)
    end

    def book(from, hours: 1, **more) = create_confirmed(learner: :sarah_koh, starts_at: t(from), ends_at: t(from) + hours.hours, **more)

    # A lesson of Sarah's that was taught and paid with her credit.
    def play(from, **more)
      travel_to t(from) - 1.day
      lesson = book(from, **more)
      travel_to lesson.ends_at
      lesson.update!(status: "completed")
      lesson
    end

    # What Airwallex says about the dispute now, then its message arriving.
    def dispute(purchase, stage, status, at: now, id: "dst_1", **more)
      travel_to at
      @fake.dispute_becomes(id, intent_id: purchase.intent_id, stage: stage, status: status, **{ amount_cents: 95_500 }.merge(more))
      Payments::Chargeback.new(id, now: Time.current).call
    end

    def wallet = Coach::Wallet.available_cents(daniel, Time.current)
    def left(purchase) = purchase.credit_batch.reload.left_minutes
    def balance = Credits.balance(payer_id: sarah.id, coach_profile_id: daniel.id, sport_id: tennis.id, now: Time.current).minutes
    def owed(purchase) = UnpaidCharge.owing.find_by(package_purchase: purchase)&.amount_cents
    def off_wallet(purchase) = CoachEarning.where(package_purchase: purchase).where.not(card_dispute_id: nil).order(:created_at).pluck(:source, :amount_cents)
    def told(user, kind) = Notification.where(user: user, kind: kind)
    def said(notice) = Push::Words.new(notice).message.then { [ _1.title, _1.body, _1.address ] }

    # { "January 2027" => [ students paid, HiCoach's fee, the coach received ] } of this purchase alone.
    def statement
      CoachEarning.where(coach_profile: daniel).where("package_purchase_id IS NULL OR package_purchase_id <> ?", @purchase.id).delete_all
      [ 2026, 2027 ].flat_map do |year|
        page = Coach::IncomeStatement.new(daniel, year: year, now: Time.current)
        next [] unless page.year == year

        page.months.map { [ "#{_1.label.delete_suffix(", so far")} #{year}", [ _1.paid, _1.fee, _1.received ] ] }.reject { _1.last.all?(&:zero?) }
      end.to_h
    end

    # M237. Sarah used 1 of the 10 hours in December. The bank takes the S$955 in January, and it ends in February.
    { "upfront" => [ [ 95_500, 3_988, 91_512 ], [ -86_349, -3_988, -82_361 ], [ 86_349, 3_988, 82_361 ] ],
      "per_lesson" => [ [ 9_550, 399, 9_151 ], [ -399, -399, 0 ], [ 399, 399, 0 ] ] }.each do |payout, (bought, taken, back)|
      test "#{payout}: HiCoach's fee goes off the coach's yearly statement when the bank takes the payment, and comes back when it is won" do
        @purchase = buy(payout: payout)
        play("2026-12-02 13:00")
        2.times { dispute(@purchase, "CHARGEBACK", "REQUIRES_RESPONSE", at: t("2027-01-10 10:00")) }
        assert_equal({ "December 2026" => bought, "January 2027" => taken }, statement)
        dispute(@purchase, "CHARGEBACK", "LOST", at: t("2027-02-10 10:00"))
        assert_equal({ "December 2026" => bought, "January 2027" => taken }, statement)
        # What Sarah then owes for the hour is what is left of it.
        assert_equal [ 9_151, 0, 9_151 ], statement.values.transpose.map(&:sum)
        assert_equal 9_151, owed(@purchase)

        2.times { dispute(@purchase, "CHARGEBACK", "WON", at: t("2027-02-20 10:00")) }
        assert_equal({ "December 2026" => bought, "January 2027" => taken, "February 2027" => back }, statement)
      end
    end

    test "the bank takes part of the payment: the yearly statement stays as it is" do
      @purchase = buy(payout: "upfront")
      before = statement
      dispute(@purchase, "CHARGEBACK", "LOST", amount_cents: 50_000)
      assert_equal before, statement
    end

    test "a booked lesson uses its hour while the bank has the payment: HiCoach has no fee on that hour either" do
      @purchase = buy
      play("2026-12-02 13:00")
      booked = book("2026-12-20 13:00")
      dispute(@purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
      travel_to booked.ends_at + 1.minute
      CardChargesJob.perform_now
      # The 2 cents the rounding left come with the last hour.
      assert_equal({ "December 2026" => [ 18_304, 0, 18_304 ] }, statement)
    end

    test "credit runs out just after the bank took the payment: HiCoach has no fee on it, until the dispute is won" do
      @purchase = buy(expiry_weeks: 4)
      play("2026-12-02 13:00")
      others = [ buy(expiry_weeks: 4, price_cents: 50_000, at: "2026-12-01 20:00"), buy(expiry_weeks: 4, price_cents: 60_000, at: "2026-12-01 20:00") ]
      # The day after the last day, before the daily run: nothing is left to take from Sarah, and Daniel isn't paid for it yet.
      dispute(@purchase, "CHARGEBACK", "REQUIRES_RESPONSE", at: t("2026-12-30 00:10"))
      before = wallet
      notices = Notification.count
      2.times { Earn.expired(now: t("2026-12-30 01:00")) }

      assert_equal 91_512, CoachEarning.where(package_purchase: @purchase).sum(:amount_cents)
      assert_equal before + 82_361 + others.sum(&:coach_cents), wallet
      assert_equal [ 9_151, notices ], [ owed(@purchase), Notification.count ]
      assert_equal -3_988, PackageFeeChange.where(package_purchase: @purchase).sum(:amount_cents)
      assert_empty PackageFeeChange.where(package_purchase: others)

      travel_to t("2026-12-30 02:00")
      assert_equal({ "December 2026" => [ 91_512, 0, 91_512 ] }, statement)
      dispute(@purchase, "CHARGEBACK", "WON", at: t("2027-01-20 10:00"))
      assert_equal({ "December 2026" => [ 91_512, 0, 91_512 ], "January 2027" => [ 3_988, 3_988, 0 ] }, statement)
    end

    test "the bank only asking is recorded against the purchase, and nothing moves" do
      purchase = buy(payout: "upfront")
      play("2026-12-02 13:00")
      travel_to now
      before = wallet

      recorded = dispute(purchase, "RFI", "REQUIRES_RESPONSE", respond_by: t("2026-12-20 10:00"))
      assert_equal [ purchase, nil, "RFI", 95_500, "FRAUDULENT", t("2026-12-20 10:00"), now ],
                   [ recorded.package_purchase, recorded.card_payment, recorded.stage, recorded.amount_cents, recorded.reason,
                     recorded.respond_by, recorded.opened_at ]
      assert_not recorded.money_taken?
      assert_equal [ before, 540, nil ], [ wallet, left(purchase), owed(purchase) ]
      assert_empty Notification.where(kind: %w[package_charge_disputed package_payment_taken_back])
    end

    test "Paid upfront, with a withdrawal asked for: the coach reads what it is now" do
      purchase = buy(payout: "upfront")
      travel_to now
      asked = Coach::Withdraw.new(daniel, now: now).call
      was = asked.amount_cents
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
      assert_equal was - 91_512, asked.reload.amount_cents
      assert_operator told(daniel.user, "package_charge_disputed").sole.body, :end_with?,
                      " Your withdrawal of #{Copy.money(was)} is now #{Copy.money(was - 91_512)}."
    end

    test "Paid upfront, part used: the unused credit's value comes off the wallet, the credit is taken, and she owes for what she used" do
      purchase = buy(payout: "upfront")
      %w[2026-12-02 2026-12-03 2026-12-04 2026-12-05].each { play("#{_1} 13:00") }
      travel_to now
      before = wallet
      assert_equal 360, balance

      recorded = dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")

      # 6 unused hours: S$915.12 less the 4 hours' value Daniel keeps (S$366.04), the rounding's 2 cents with it.
      assert_equal [ [ "chargeback", -54_908 ] ], off_wallet(purchase)
      assert_equal before - 54_908, wallet
      assert_equal [ 0, 0 ], [ left(purchase), balance ]
      assert_equal [ 360, 54_908 ], [ recorded.credit_minutes, recorded.credit_cents ]
      # She owes what Daniel keeps for the 4 hours she used, and can't book until it is paid.
      assert_equal 36_604, owed(purchase)
      assert UnpaidCharge.owing_by?(sarah)
      # The parts add up: to what the coach received, and with HiCoach's fee to what she paid.
      assert_equal purchase.coach_cents, 54_908 + 36_604
      assert_equal purchase.charged_cents, 54_908 + 36_604 + purchase.fee.package_fee_cents(95_500, 10)

      assert_equal [ "Package payment disputed",
                     "Sarah disputed the payment for 10 hours of tennis and the bank took it back. S$549.08 is off your wallet for " \
                     "the 6 h not used, and goes back if the dispute is won.", "/wallet" ],
                   said(told(daniel.user, "package_charge_disputed").sole)
      assert_equal [ "Package payment taken back",
                     "Your bank took back the S$955 you paid for 10 hours of tennis with Daniel. Your 6 h of unused credit can't be " \
                     "booked. You owe S$366.04 for the credit you used, and can't book until it is paid. Message HiCoach on " \
                     "WhatsApp at +65 9737 5966 to pay it.", "/my/packages" ],
                   said(told(sarah, "package_payment_taken_back").sole)
      assert_equal [ "Disputed package payment, Sarah Koh", -54_908, nil ],
                   Coach::Wallet.new(daniel, now: now).call[:earnings].first.values_at(:title, :amount_cents, :available_on)

      # The same message again, the dispute answered, then lost for good: nothing more happens.
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE", at: now + 1.hour)
      dispute(purchase, "CHARGEBACK", "CHALLENGED", at: now + 2.hours)
      dispute(purchase, "CHARGEBACK", "LOST", at: now + 3.hours)
      assert_equal [ 1, [ [ "chargeback", -54_908 ] ], 36_604, before - 54_908 ],
                   [ CardDispute.count, off_wallet(purchase), owed(purchase), wallet ]
      assert_equal [ 1, 1 ], [ told(daniel.user, "package_charge_disputed").count, told(sarah, "package_payment_taken_back").count ]
      assert_equal now, recorded.reload.opened_at
    end

    test "Paid per lesson, part used: nothing comes off the wallet, the money still held is never paid, and she owes what Daniel was paid" do
      purchase = buy
      %w[2026-12-02 2026-12-03 2026-12-04].each { play("#{_1} 13:00") }
      travel_to now
      before = wallet + Coach::Wallet.pending_earnings(daniel, now).sum(:amount_cents)
      assert_equal 27_453, purchase.reload.paid_out_cents

      recorded = dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")

      assert_empty off_wallet(purchase)
      assert_equal before, wallet + Coach::Wallet.pending_earnings(daniel, now).sum(:amount_cents)
      assert_equal [ 0, 420, 64_059 ], [ left(purchase), recorded.credit_minutes, recorded.credit_cents ]
      assert_equal 27_453, owed(purchase)
      assert_equal purchase.coach_cents, 64_059 + 27_453
      # Nothing more ever reaches the wallet for the 7 hours, not when their last day passes either.
      Earn.expired(now: t("2028-01-01 01:00"))
      assert_equal 3, CoachEarning.where(package_purchase: purchase).count

      assert_equal "Sarah disputed the payment for 10 hours of tennis and the bank took it back. The 7 h not used can't be booked, " \
                   "and pays you nothing unless the dispute is won.", said(told(daniel.user, "package_charge_disputed").sole).second
    end

    test "nothing used: everything the coach received goes back, and she owes nothing" do
      purchase = buy(payout: "upfront")
      travel_to now
      before = wallet

      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")

      assert_equal [ [ "chargeback", -91_512 ] ], off_wallet(purchase)
      assert_equal [ before - 91_512, 0, nil ], [ wallet, left(purchase), owed(purchase) ]
      assert_not UnpaidCharge.owing_by?(sarah)
      assert_equal "Your bank took back the S$955 you paid for 10 hours of tennis with Daniel. Your 10 h of unused credit can't be booked.",
                   said(told(sarah, "package_payment_taken_back").sole).second
      # A lesson she books now gets none of it: her card pays.
      assert_equal 0, book("2026-12-15 13:00").reload.reserved_credit_minutes
    end

    [ "upfront", "per_lesson" ].each do |payout|
      test "every hour used, #{payout}: nothing comes off the coach, and she owes all the coach received" do
        purchase = buy(payout: payout, at: "2026-11-01 10:00")
        (10..19).each { play("2026-11-#{_1} 13:00") }
        travel_to now
        before = wallet

        recorded = dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")

        assert_equal [ 0, 0 ], [ recorded.credit_minutes, recorded.credit_cents ]
        assert_equal [ [], before, 91_512 ], [ off_wallet(purchase), wallet, owed(purchase) ]
        assert_empty told(daniel.user, "package_charge_disputed"), "no money or credit of the coach's moved"
        assert_equal "Your bank took back the S$955 you paid for 10 hours of tennis with Daniel. You owe S$915.12 for the credit you " \
                     "used, and can't book until it is paid. Message HiCoach on WhatsApp at +65 9737 5966 to pay it.",
                     said(told(sarah, "package_payment_taken_back").sole).second
      end
    end

    test "part of an hour used, Paid upfront: its value is rounded down once, and the parts add up to what the coach received" do
      purchase = buy(payout: "upfront")
      play("2026-12-02 13:00", hours: 1.5)

      recorded = dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")

      # 1 h 30 min used: S$91.51 x 1.5 = S$137.265, kept as S$137.26; the rest goes back.
      assert_equal [ 510, 77_786, 13_726 ], [ recorded.credit_minutes, recorded.credit_cents, owed(purchase) ]
      assert_equal purchase.coach_cents, 77_786 + 13_726
    end

    test "part of an hour used, Paid per lesson: she owes what the coach was paid, cent for cent" do
      purchase = buy
      [ "2026-12-02 13:00", "2026-12-03 13:00" ].each { play(_1, hours: 0.5) }

      recorded = dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")

      # Two half hours: each paid S$45.75 (S$45.755 rounded down), so Daniel was paid S$91.50, not S$91.51.
      assert_equal [ 540, 82_362, 9_150 ], [ recorded.credit_minutes, recorded.credit_cents, owed(purchase) ]
      assert_equal purchase.coach_cents, 82_362 + 9_150
    end

    test "a dispute that is won puts back exactly what was taken, once; taken further, it is all taken again" do
      purchase = buy(payout: "upfront")
      %w[2026-12-02 2026-12-03 2026-12-04 2026-12-05].each { play("#{_1} 13:00") }
      travel_to now
      before = wallet
      last_day = purchase.credit_batch.expires_on
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")

      recorded = dispute(purchase, "CHARGEBACK", "WON", at: now + 1.hour)
      assert_not recorded.money_taken?
      assert_equal [ [ "chargeback", -54_908 ], [ "chargeback_returned", 54_908 ] ], off_wallet(purchase)
      assert_equal [ before, 360, 360, nil ], [ wallet, left(purchase), balance, owed(purchase) ]
      assert_equal [ 0, 0, 0, last_day ],
                   [ recorded.credit_minutes, recorded.credit_cents, purchase.reload.paid_back_cents, purchase.credit_batch.expires_on ]
      assert_not UnpaidCharge.owing_by?(sarah)
      assert_equal [ "Package payment back", "Sarah disputed the payment for 10 hours of tennis and the bank gave it back. S$549.08 is back " \
                                             "in your wallet, and the 6 h of credit can be booked again.", "/wallet" ],
                   said(told(daniel.user, "package_dispute_returned").sole)
      assert_equal [ "Package credit is back", "Your bank gave back the S$955 you paid for 10 hours of tennis with Daniel. Your 6 h of credit " \
                                               "can be booked again. You no longer owe S$366.04 for the credit you used.", "/my/packages" ],
                   said(told(sarah, "package_payment_given_back").sole)
      assert_equal "Disputed package payment returned, Sarah Koh", Coach::Wallet.new(daniel, now: Time.current).call[:earnings].first[:title]

      # The same message again: nothing is given back twice.
      dispute(purchase, "CHARGEBACK", "WON", at: now + 2.hours)
      assert_equal [ before, 360, 2 ], [ wallet, left(purchase), off_wallet(purchase).size ]
      assert_equal 1, told(sarah, "package_payment_given_back").count

      dispute(purchase, "PRE_ARBITRATION", "PENDING_CLOSURE", at: now + 3.hours)
      assert_equal [ before - 54_908, 0, 36_604 ], [ wallet, left(purchase), owed(purchase) ]
      assert_equal 3, off_wallet(purchase).size
    end

    test "Paid per lesson, won: the credit is back, and the coach is paid for it as it is used, to the cent" do
      purchase = buy
      %w[2026-12-02 2026-12-03 2026-12-04].each { play("#{_1} 13:00") }
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
      assert_equal now, purchase.reload.settled_at, "nothing more was to be paid for it"

      dispute(purchase, "CHARGEBACK", "REVERSED", at: now + 1.hour)
      assert_equal [ 420, 0, nil, nil ], [ left(purchase), purchase.reload.paid_back_cents, purchase.settled_at, owed(purchase) ]

      (14..20).each { play("2026-12-#{_1} 13:00") }
      assert_equal [ 91_512, 0 ], [ purchase.reload.paid_out_cents, left(purchase) ]
      assert_not_nil purchase.settled_at
    end

    test "before a chargeback nothing is taken unless the dispute is given up; a dropped one gives it back" do
      purchase = buy(payout: "upfront")
      travel_to now
      before = wallet

      dispute(purchase, "PRE_CHARGEBACK", "REQUIRES_RESPONSE")
      assert_equal [ before, 600 ], [ wallet, left(purchase) ]
      dispute(purchase, "PRE_CHARGEBACK", "ACCEPTED")
      assert_equal [ before - 91_512, 0 ], [ wallet, left(purchase) ]
      dispute(purchase, "PRE_CHARGEBACK", "REVERSED")
      assert_equal [ before, 600 ], [ wallet, left(purchase) ]
    end

    [ [ "upfront", 91_512 ], [ "per_lesson", 9_151 ] ].each do |payout, paid_before|
      test "credit past its last day, #{payout}: it is the coach's already, nothing is taken, and she owes only for what she used" do
        purchase = buy(payout: payout, at: "2026-11-01 10:00", expiry_weeks: 4)
        play("2026-11-10 13:00")
        # Sun 29 Nov was its last day. The day after, a "Paid per lesson" package pays the coach for the 9 hours.
        travel_to now
        assert_equal paid_before, purchase.reload.paid_out_cents
        Earn.expired(now: now)
        assert_equal 91_512, purchase.reload.paid_out_cents
        before = wallet

        recorded = dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")

        assert_equal [ 0, 0, before, 9_151 ], [ recorded.credit_minutes, recorded.credit_cents, wallet, owed(purchase) ]
        assert_equal 91_512, purchase.reload.paid_out_cents
        assert_empty told(daniel.user, "package_charge_disputed")
      end
    end

    test "credit a booked lesson holds stays with the lesson: owed for once it is taught, taken if it is cancelled free" do
      purchase = buy(payout: "upfront")
      play("2026-12-02 13:00")
      travel_to now
      taught_later = book("2026-12-15 13:00")
      cancelled_later = book("2026-12-16 13:00")
      before = wallet

      recorded = dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
      # 7 free hours are taken; the 2 booked hours and the hour used stay with Daniel for now.
      assert_equal [ 420, 64_059, before - 64_059, 9_151 ], [ recorded.credit_minutes, recorded.credit_cents, wallet, owed(purchase) ]
      assert_equal [ [ "confirmed", 60 ], [ "confirmed", 60 ] ],
                   [ taught_later, cancelled_later ].map { [ _1.reload.status, _1.reserved_credit_minutes ] }

      # A third lesson, booked by card for the same day: the credit that comes free must not pay for it.
      by_card = book("2026-12-17 13:00")
      assert_equal 0, by_card.reload.reserved_credit_minutes

      travel_to t("2026-12-14 09:00")
      Lessons::CancelByStudent.new(sarah, cancelled_later, scope: "this_lesson", now: Time.current).call
      assert_equal [ 480, 73_210, before - 73_210 ], [ recorded.reload.credit_minutes, recorded.credit_cents, wallet ]
      assert_equal [ 0, 0 ], [ left(purchase), by_card.reload.reserved_credit_minutes ]
      assert_equal [ 420, 60 ], told(daniel.user, "package_charge_disputed").order(:created_at).map { _1.data["minutes"] }

      travel_to taught_later.ends_at
      taught_later.update!(status: "completed")
      # Two hours used now: she owes for both, and the parts add up to what Daniel received.
      assert_equal [ 18_302, 73_210 ], [ owed(purchase), recorded.reload.credit_cents ]
      assert_equal purchase.coach_cents, 18_302 + 73_210

      # Won after all: exactly what was taken comes back. The 8 hours are hers again, and one of them goes at
      # once to the lesson she has booked, as any credit that comes back does.
      travel_to taught_later.ends_at + 1.hour
      owing = wallet
      dispute(purchase, "CHARGEBACK", "WON", at: Time.current)
      assert_equal [ owing + 73_210, nil, 0 ], [ wallet, owed(purchase), recorded.reload.credit_minutes ]
      assert_equal [ 420, 60 ], [ left(purchase), by_card.reload.reserved_credit_minutes ]
    end

    test "Paid per lesson: a booked lesson taught after the bank took the money still pays the coach, and she owes for it" do
      purchase = buy
      play("2026-12-02 13:00")
      travel_to now
      booked = book("2026-12-15 13:00")

      recorded = dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
      assert_equal [ 480, 73_208, 9_151, nil ], [ recorded.credit_minutes, recorded.credit_cents, owed(purchase), purchase.reload.settled_at ]

      travel_to booked.ends_at
      booked.update!(status: "completed")
      # The last of the credit: its hour and the 2 cents the rounding left.
      assert_equal [ 9_151, 9_153 ], CoachEarning.where(package_purchase: purchase, source: "package_credit_used").order(:created_at).pluck(:amount_cents)
      assert_equal 18_304, owed(purchase)
      assert_equal purchase.coach_cents, 18_304 + 73_208
    end

    test "on the credit's last day it is still hers to lose: the bank takes the payment, and the credit goes with it" do
      purchase = buy(expiry_weeks: 4)
      assert_equal Date.new(2026, 12, 29), purchase.credit_batch.expires_on
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE", at: t("2026-12-29 22:00"))
      assert_equal [ 0, [ 600 ] ], [ left(purchase), told(sarah, "package_payment_taken_back").map { _1.data["minutes"] } ]
    end

    test "the bank has the money of a package whose credit is all booked: another bought by hand doesn't take its renewal's place" do
      purchase = buy(hours: 2, price_cents: 19_000)
      book("2026-12-20 13:00", hours: 2)
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE", amount_cents: 19_000)
      package = purchase.package
      run = Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: Time.current, **yes_another(package, sarah))
      intent_id = run.start[:intent_id]
      @fake.approve(intent_id)
      assert_equal "paid", run.finish(intent_id).status
      assert_nil purchase.reload.renewed_at
    end

    test "a renewed package: only the purchase that is disputed is touched, and a package the bank took back doesn't renew" do
      give_card(sarah)
      first = buy(payout: "upfront")
      first.update!(auto_renew: true)
      (2..10).each { play("2026-12-#{format('%02d', _1)} 13:00") }
      travel_to now
      perform_enqueued_jobs(only: RenewPackageJob) { book("2026-12-13 13:00") }
      renewal = PackagePurchase.paid.find_by!(renewed_from: first)
      assert_equal [ 0, 600 ], [ left(first), left(renewal) ]
      before = wallet

      # The renewal is disputed: its 10 unused hours are taken; the first package's booked hour is not.
      dispute(renewal, "CHARGEBACK", "REQUIRES_RESPONSE")
      assert_equal [ before - 91_512, 0, nil ], [ wallet, left(renewal), owed(renewal) ]
      assert_equal 60, CreditUse.where(credit_batch: first.credit_batch, status: "reserved").sum(:minutes)
      assert_nil CardDispute.find_by(package_purchase: first)

      # Its credit is gone, but not used: the hourly check buys nothing more and tells her of no renewal.
      assert_no_difference -> { PackagePurchase.count } do
        Renew.sweep(now: now + 1.hour)
      end
      assert_empty told(sarah, "package_renews_soon")
      assert_empty @fake.captured.select { _1.second == 95_500 }.drop(2)
    end

    test "a refund settled by hand is named to staff only while the bank has the money: then the student can have it twice" do
      purchase = buy
      purchase.card_refunds.create!(amount_cents: 9500, status: "failed", failure_reason: "expired", settled_at: now, settled_by: users(:nina))
      assert_not_includes Chargeback.note(dispute(purchase, "RFI", "REQUIRES_RESPONSE")).to_s, "settled by hand"
      assert_match(/S\$95 was already settled by hand.*check that nobody got it twice/, Chargeback.note(dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")))
      assert_not_includes Chargeback.note(dispute(purchase, "CHARGEBACK", "WON")).to_s, "settled by hand"
    end

    test "a dispute of only part of the payment takes nothing: staff settle it by hand" do
      purchase = buy(payout: "upfront")
      play("2026-12-02 13:00")
      travel_to now
      before = wallet

      recorded = dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE", amount_cents: 30_000)
      assert recorded.money_taken?
      assert_equal [ 30_000, before, 540, nil ], [ recorded.amount_cents, wallet, left(purchase), owed(purchase) ]
      assert_equal "part of the payment: nothing is taken, settle it by hand once the dispute is over", Chargeback.note(recorded)
      assert_equal "part of the payment: nothing is taken, settle it by hand", Chargeback.note(dispute(purchase, "CHARGEBACK", "LOST", amount_cents: 30_000))
    end

    # The bank takes the S$955 in two parts, S$500 and then S$455 (M221).
    PARTS = { "dst_a" => 50_000, "dst_b" => 45_500 }.freeze
    def part(purchase, id, status, at:) = dispute(purchase, "CHARGEBACK", status, id: id, at: at, amount_cents: PARTS.fetch(id))
    # [ what she owes, her unused minutes, what is off the wallet ].
    def taken_of(purchase) = [ owed(purchase), left(purchase), off_wallet(purchase).sum(&:last) ]

    { "upfront" => -54_908, "per_lesson" => 0 }.each do |payout, off|
      test "a payment taken back in two parts (#{payout}) counts as if it had been taken at once, and comes back when one part does" do
        purchase = buy(payout: payout)
        %w[2026-12-02 2026-12-03 2026-12-04 2026-12-05].each { play("#{_1} 13:00") }
        first = part(purchase, "dst_a", "REQUIRES_RESPONSE", at: now)
        assert_equal [ nil, 360, 0 ], taken_of(purchase)

        second = part(purchase, "dst_b", "REQUIRES_RESPONSE", at: now + 1.hour)
        assert_equal [ 36_604, 0, off ], taken_of(purchase)
        assert_equal [ 360, 0 ], [ first, second ].map { _1.reload.credit_minutes }
        assert_equal [ 1, 1 ], [ told(sarah, "package_payment_taken_back").count, told(daniel.user, "package_charge_disputed").count ]
        together = "counted with the bank's other disputes of this payment, which make up all of it; "
        assert_equal [ true, true ], [ first, second ].map { Chargeback.note(_1.reload).start_with?(together) }

        # Either message again, and credit that is settled, change nothing.
        part(purchase, "dst_a", "CHALLENGED", at: now + 2.hours)
        Chargeback.follow([ purchase.id ], now: Time.current)
        assert_equal [ 36_604, 0, off ], taken_of(purchase)

        # HiCoach wins the second: the bank has a part again, and that is for staff.
        part(purchase, "dst_b", "WON", at: now + 3.hours)
        assert_equal [ nil, 360, 0 ], taken_of(purchase)
        assert_equal "part of the payment: nothing is taken, settle it by hand once the dispute is over", Chargeback.note(first.reload)
        assert_equal [ 1, 1 ], [ told(sarah, "package_payment_given_back").count, told(daniel.user, "package_dispute_returned").count ]
      end
    end

    test "two parts that don't make up the payment, or of which the bank only asks about one, take nothing" do
      purchase = buy(payout: "upfront")
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE", id: "dst_a", amount_cents: 50_000)
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE", id: "dst_b", amount_cents: 45_499)
      dispute(purchase, "RFI", "REQUIRES_RESPONSE", id: "dst_c", amount_cents: 45_500)
      assert_equal [ nil, 600, 0 ], taken_of(purchase)
      assert_empty Notification.where(kind: %w[package_charge_disputed package_payment_taken_back])
    end

    test "two disputes that may be the same money under two numbers take nothing, and staff are sent to look" do
      # What the bank's disputes are of, of S$955, and what they come to.
      [ [ [ 50_000, 50_000 ], "S$1,000" ], [ [ 47_750, 47_750 ], "S$955" ], [ [ 50_000, 60_000 ], "S$1,100" ] ].each do |amounts, sum|
        ActiveRecord::Base.transaction do
          purchase = buy(payout: "upfront")
          first = dispute(purchase, "CHARGEBACK", "LOST", id: "dst_a", amount_cents: amounts.first)
          second = dispute(purchase, "PRE_ARBITRATION", "REQUIRES_RESPONSE", id: "dst_b", amount_cents: amounts.last, at: now + 1.hour)
          assert_equal [ nil, 600, 0 ], taken_of(purchase)
          assert_empty Notification.where(kind: %w[package_charge_disputed package_payment_taken_back])
          look = "the bank's disputes of this payment come to #{sum}, and S$955 was paid, so two of them may be the same money: " \
                 "nothing is taken. Look them up in Airwallex, then settle it by hand"
          assert_equal [ look, "#{look} once the dispute is over" ], [ first, second ].map { Chargeback.note(CardDispute.find(_1.id)) }
          raise ActiveRecord::Rollback
        end
      end
    end

    test "a part that comes again under another number changes nothing, whichever of the two goes back" do
      purchase = buy(payout: "upfront")
      PARTS.each_key { |id| part(purchase, id, "LOST", at: now) }
      assert_equal [ nil, 0, -91_512 ], taken_of(purchase)
      again = -> { dispute(purchase, "PRE_ARBITRATION", _1, id: "dst_c", amount_cents: 50_000, at: now + 1.hour) }
      again.call("REQUIRES_RESPONSE")
      assert_equal [ nil, 0, -91_512 ], taken_of(purchase)
      part(purchase, "dst_a", "WON", at: now + 2.hours)
      assert_equal [ nil, 0, -91_512 ], taken_of(purchase)
      again.call("WON")
      assert_equal [ nil, 600, 0 ], taken_of(purchase)
    end

    test "two parts: the coach reads that it doesn't come back once both are lost, and not before" do
      purchase = buy(payout: "upfront")
      PARTS.each_key { |id| part(purchase, id, "REQUIRES_RESPONSE", at: now) }
      assert_includes said(told(daniel.user, "package_charge_disputed").sole).second, "goes back if the dispute is won"
      part(purchase, "dst_a", "LOST", at: now + 1.hour)
      assert_empty told(daniel.user, "package_dispute_lost")
      2.times { part(purchase, "dst_b", "LOST", at: now + 2.hours) }
      assert_equal [ 91_512, 600 ], told(daniel.user, "package_dispute_lost").sole.data.values_at("amount_cents", "minutes")
      assert_equal [ nil, 0, -91_512 ], taken_of(purchase)
    end

    test "S$500 lost, S$500 again under another number and open, S$455 lost: the lost two are all of it, so Daniel reads that it is gone" do
      purchase = buy(payout: "upfront")
      part(purchase, "dst_a", "LOST", at: now)
      again = -> { dispute(purchase, "PRE_ARBITRATION", _1, id: "dst_c", amount_cents: 50_000, at: Time.current + 1.hour) }
      again.call("REQUIRES_RESPONSE")
      part(purchase, "dst_b", "LOST", at: now + 2.hours)
      assert_equal [ nil, 0, -91_512 ], taken_of(purchase)
      again.call("LOST")
      assert_match(/S\$915\.12 is off your wallet for the 10 h not used\.\z/, said(told(daniel.user, "package_charge_disputed").sole).second)
      assert_empty told(daniel.user, "package_dispute_lost")
      assert_equal [ nil, 0, -91_512 ], taken_of(purchase)
    end

    test "she pays for the hours used while two parts had it all, and one is won: staff read at both that she paid" do
      purchase = buy(payout: "upfront")
      4.times { play("2026-12-0#{_1 + 2} 13:00") }
      PARTS.each_key { |id| part(purchase, id, "REQUIRES_RESPONSE", at: now) }
      assert_equal 36_604, owed(purchase)
      UnpaidCharge.owing.find_by!(package_purchase: purchase).update!(paid_at: now, paid_to: "hicoach", marked_paid_by: users(:nina))
      part(purchase, "dst_b", "WON", at: now + 1.hour)
      paid = "the student paid S$366.04 for the credit used while the bank had the money: look at it by hand"
      assert_equal [ "part of the payment: nothing is taken, settle it by hand once the dispute is over; #{paid}",
                     "part of the payment: nothing is taken, settle it by hand; #{paid}" ],
                   PARTS.keys.map { Chargeback.note(CardDispute.find_by!(airwallex_id: _1)) }
    end

    test "two disputes of one purchase: its credit and what she owes follow whichever has the money, in any order" do
      purchase = buy(payout: "upfront")
      %w[2026-12-02 2026-12-03 2026-12-04 2026-12-05].each { play("#{_1} 13:00") }
      state = -> { [ owed(purchase), left(purchase), off_wallet(purchase).sum(&:last) ] }
      notices = -> { [ told(sarah, "package_payment_taken_back"), told(daniel.user, "package_charge_disputed"),
                       told(sarah, "package_payment_given_back"), told(daniel.user, "package_dispute_returned") ].map(&:count) }
      dispute(purchase, "RFI", "REQUIRES_RESPONSE", id: "dst_old")
      dispute(purchase, "RFI", "WON", id: "dst_old", at: now + 1.hour)
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE", id: "dst_new", at: now + 2.hours)
      assert_equal [ [ 36_604, 0, -54_908 ], [ 1, 1, 0, 0 ] ], [ state.call, notices.call ]

      # The older dispute's message arrives once more: the newer one still has the money, so she still owes,
      # and nobody is told anything.
      dispute(purchase, "RFI", "WON", id: "dst_old", at: now + 3.hours)
      assert_equal [ [ 36_604, 0, -54_908 ], [ 1, 1, 0, 0 ] ], [ state.call, notices.call ]

      # The older one becomes a chargeback too, then the newer one is won: the older still has the money, so
      # the credit stays taken (it is the older one's now) and nothing reaches anybody.
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE", id: "dst_old", at: now + 4.hours)
      dispute(purchase, "CHARGEBACK", "WON", id: "dst_new", at: now + 5.hours)
      assert_equal [ [ 36_604, 0, -54_908 ], [ 1, 1, 0, 0 ] ], [ state.call, notices.call ]
      assert_equal({ "dst_old" => 360, "dst_new" => 0 }, CardDispute.pluck(:airwallex_id, :credit_minutes).to_h)

      # A lesson's credit being settled changes nothing either, whichever dispute is read first.
      Chargeback.follow([ purchase.id ], now: Time.current)
      assert_equal [ [ 36_604, 0, -54_908 ], [ 1, 1, 0, 0 ] ], [ state.call, notices.call ]

      # Both over: it all goes back, once.
      dispute(purchase, "CHARGEBACK", "REVERSED", id: "dst_old", at: now + 6.hours)
      assert_equal [ [ nil, 360, 0 ], [ 1, 1, 1, 1 ] ], [ state.call, notices.call ]
    end

    test "credit used after she paid what she owed is owed as one more charge, and she is told once of each amount" do
      nina = users(:nina)
      StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true)
      purchase = buy(payout: "upfront")
      play("2026-12-02 13:00")
      travel_to now
      first, second = book("2026-12-14 13:00"), book("2026-12-15 13:00")
      all = -> { UnpaidCharge.where(package_purchase: purchase).order(:created_at).map { [ _1.amount_cents, _1.paid? ] } }
      owed_told = -> { told(sarah, "package_payment_taken_back").order(:created_at).map { _1.data.values_at("minutes", "owed_cents") } }

      dispute(purchase, "CHARGEBACK", "LOST")
      assert_equal [ [ 9_151, false ] ], all.call
      Payments::Unpaid.mark_paid(UnpaidCharge.owing.find_by!(package_purchase: purchase), to: "hicoach", by: nina, now: now)
      assert_not UnpaidCharge.owing_by?(sarah)

      # A booked lesson is taught: 2 hours used, 1 paid for. The other is owed, and what she paid is left as it is.
      travel_to first.ends_at
      first.update!(status: "completed")
      assert_equal [ [ 9_151, true ], [ 9_151, false ] ], all.call
      assert UnpaidCharge.owing_by?(sarah)

      # The next one, with nothing paid in between: what is owing goes up, and she is told the new amount.
      travel_to second.ends_at
      second.update!(status: "completed")
      assert_equal [ [ 9_151, true ], [ 18_302, false ] ], all.call
      assert_equal [ [ 420, 9_151 ], [ 0, 9_151 ], [ 0, 18_302 ] ], owed_told.call
      assert_equal "Your bank took back the S$955 you paid for 10 hours of tennis with Daniel. You owe S$183.02 for the credit you " \
                   "used, and can't book until it is paid. Message HiCoach on WhatsApp at +65 9737 5966 to pay it.",
                   said(told(sarah, "package_payment_taken_back").order(:created_at).last).second

      # The bank's message again: nothing is owed twice, and she is told nothing more.
      recorded = dispute(purchase, "CHARGEBACK", "LOST", at: Time.current + 1.hour)
      assert_equal [ [ [ 9_151, true ], [ 18_302, false ] ], 3 ], [ all.call, owed_told.call.size ]
      assert_equal "7 h of unused credit taken from the student, S$640.59 off the coach's wallet; the student owes S$183.02 for the " \
                   "credit used; the student paid S$91.51 for the credit used", Chargeback.note(recorded)

      # Won: what is still owing is dropped, what she paid stays. Taken further: only the rest is owed again.
      dispute(purchase, "CHARGEBACK", "WON", at: Time.current + 1.hour)
      assert_equal [ [ 9_151, true ] ], all.call
      assert_equal [ 420, 18_302 ], told(sarah, "package_payment_given_back").sole.data.values_at("minutes", "owed_cents")
      dispute(purchase, "PRE_ARBITRATION", "REQUIRES_RESPONSE", at: Time.current + 1.hour)
      assert_equal [ [ 9_151, true ], [ 18_302, false ] ], all.call
    end

    test "money that went back to the card when the coach was removed is left to staff, who are told beside the dispute" do
      purchase = buy(payout: "upfront")
      %w[2026-12-02 2026-12-03 2026-12-04 2026-12-05].each { play("#{_1} 13:00") }
      travel_to now
      daniel.update!(removed_at: now)
      PayBack.call(daniel, now: now)
      assert_equal [ 54_908, 0 ], [ purchase.card_refunds.sum(:amount_cents), left(purchase) ]

      # She disputes all S$955 all the same. What happens by itself is as ever: nothing is left to take, and she
      # owes for the 4 hours she used. The S$549.08 she now has twice is for staff.
      recorded = dispute(purchase, "CHARGEBACK", "LOST", at: now + 1.hour)
      assert_equal [ 0, [], 36_604 ], [ recorded.credit_minutes, off_wallet(purchase), owed(purchase) ]
      assert_equal "the student owes S$366.04 for the credit used; S$549.08 that HiCoach gave back isn't sent yet: look here again in 10 minutes",
                   Chargeback.note(recorded)
      purchase.card_refunds.update_all(status: "sent")
      recorded.reload
      assert_equal "the student owes S$366.04 for the credit used; S$549.08 of this payment was already refunded to the card: " \
                   "it is not in what the student owes, settle it by hand", Chargeback.note(recorded)

      # A refund that failed never reached her card, so staff aren't told she has it.
      purchase.card_refunds.update_all(status: "failed")
      assert_equal "the student owes S$366.04 for the credit used", Chargeback.note(recorded.reload)
      purchase.card_refunds.update_all(status: "done")

      # While the bank only asks, or once the money is back, there is nothing to settle.
      assert_nil Chargeback.note(dispute(purchase, "CHARGEBACK", "WON", at: now + 2.hours))
    end

    test "a wallet that can't cover it: a withdrawal not yet paid is made smaller first, then the coach owes" do
      purchase = buy(payout: "upfront")
      travel_to now
      asked = Coach::Withdraw.new(daniel, now: now).call
      assert_equal 0, wallet

      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
      assert_equal [ asked.amount_cents - 91_512, 91_512, 0 ], [ asked.reload.amount_cents, asked.reduced_cents, wallet ]
    end

    test "what she owes is paid to HiCoach outside the app: no card is tried, and the coach earns nothing more" do
      nina = users(:nina)
      StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true)
      give_card(sarah)
      purchase = buy(payout: "upfront")
      play("2026-12-02 13:00")
      dispute(purchase, "CHARGEBACK", "LOST")
      charge = UnpaidCharge.owing.find_by!(package_purchase: purchase)
      assert_equal [ 9_151, "package_disputed", sarah, "package" ], [ charge.amount_cents, charge.reason, charge.payer, charge.noun ]

      # "Your card": the line, no Pay now for it, and Pay now tries no card.
      page = Student::CardPage.new(sarah, now: now)
      assert_equal [ "S$91.51 to pay", nil, "You can't book another lesson until this is paid." ], [ page.owed_title, page.pay_button, page.owed_hint ]
      assert_equal "S$91.51 for the credit you used with Daniel isn't paid: your bank took back the payment for the package. " \
                   "Message HiCoach on WhatsApp at +65 9737 5966 to pay it.", page.line(charge)
      held_before = @fake.held.size
      assert_empty Payments::Unpaid.pay(sarah, now: now)
      assert_equal held_before, @fake.held.size
      assert_equal [ nil, nil ], Student::CardPage.pay(sarah, now: now).then { [ _1.notice, _1.refusal ] }

      # Booking and buying are closed to her until it is paid.
      link = PackageLink.create!(coach_profile: daniel, package: purchase.package)
      assert_equal "package_owed", assert_raises(Requests::Refused) { Buy.new(link, sarah, now: now).call }.code

      earned = CoachEarning.where(coach_profile: daniel).sum(:amount_cents)
      [ -> { Payments::Unpaid.cover(charge, by: nina, now: now) }, -> { Payments::Unpaid.mark_paid(charge, to: "coach", by: nina, now: now) } ].each do |refused|
        assert_equal Payments::Unpaid::COACH_KEPT, assert_raises(Admin::Refused, &refused).message
      end
      Payments::Unpaid.mark_paid(charge, to: "hicoach", by: nina, now: now)
      assert_equal [ "hicoach", nina, now ], [ charge.reload.paid_to, charge.marked_paid_by, charge.paid_at ]
      assert_equal earned, CoachEarning.where(coach_profile: daniel).sum(:amount_cents)
      assert_not UnpaidCharge.owing_by?(sarah)
      paid = Push::Words.for(told(sarah, "owed_marked_paid").sole)
      assert_equal [ "HiCoach marked the #{Copy.money(charge.amount_cents)} for the credit you used with Daniel as paid to HiCoach. You can book again.", "/my/packages" ],
                   [ paid.body, paid.address ]
      assert_equal "That package is paid already.", assert_raises(Admin::Refused) { Payments::Unpaid.mark_paid(charge, to: "hicoach", by: nina, now: now) }.message

      # Paid, and then the dispute is won: the payment stays on record, for staff to look at.
      recorded = dispute(purchase, "CHARGEBACK", "WON", at: now + 1.day)
      assert charge.reload.paid?
      assert_equal "the student paid S$91.51 for the credit used while the bank had the money: look at it by hand", Chargeback.note(recorded)
    end

    test "a payer whose account is switched off is told nothing, and the credit is taken all the same" do
      purchase = buy(payout: "upfront")
      play("2026-12-02 13:00")
      travel_to now
      sarah.update!(switched_off_at: now)

      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
      assert_equal [ 0, 9_151 ], [ left(purchase), owed(purchase) ]
      assert_empty told(sarah, "package_payment_taken_back")
    end

    test "the coach's lists and the staff's sums read it right" do
      purchase = buy(payout: "upfront")
      %w[2026-12-02 2026-12-03 2026-12-04 2026-12-05].each { play("#{_1} 13:00") }
      travel_to now
      spent = -> { Admin::Students::Page.new(sarah, now: Time.current).spent_cents }
      year = -> { Coach::IncomeStatement.new(daniel, year: "2026", now: Time.current).then { [ _1.paid, _1.fee, _1.received ] } }
      paid, fee, received = year.call
      assert_equal 95_500, spent.call

      recorded = dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")

      # The bank has all she paid. The coach's year: the coach received that much less, the package's fee of S$39.88 is off
      # too (M237), and the students paid less by both.
      assert_equal 0, spent.call
      assert_equal [ paid - 54_908 - 3_988, fee - 3_988, received - 54_908 ], year.call
      # The package isn't "finishing": its credit was taken, not booked.
      assert_empty Coach::StudentsToContact.new(daniel, now: now).finishing_packages
      assert_equal "6 h of unused credit taken from the student, S$549.08 off the coach's wallet; the student owes S$366.04 for the credit used",
                   Chargeback.note(recorded)
    end

    test "Airwallex's message about a package's payment is acted on" do
      purchase = buy(payout: "upfront")
      travel_to now
      @fake.dispute_becomes("dst_1", intent_id: purchase.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 95_500)
      body = { name: "payment_dispute.requires_response", data: { object: { id: "dst_1" } } }.to_json
      timestamp = (now.to_f * 1000).to_i.to_s
      ENV["AIRWALLEX_WEBHOOK_SECRET"] = "whsec_test"
      signature = OpenSSL::HMAC.hexdigest("SHA256", "whsec_test", timestamp + body)

      2.times { Payments::Webhook.new(body: body, timestamp: timestamp, signature: signature, now: now).call }

      assert_equal [ purchase ], CardDispute.all.map(&:package_purchase)
      assert_equal [ 0, [ [ "chargeback", -91_512 ] ] ], [ left(purchase), off_wallet(purchase) ]
    ensure
      ENV.delete("AIRWALLEX_WEBHOOK_SECRET")
    end

    test "a lesson cancelled while the bank has the money: the coach reads where its credit went, and once HiCoach wins, that it is back" do
      purchase = buy
      booked = book("2026-12-20 10:00")
      coach_reads = -> { Coach::LessonDetails.new(daniel, Lesson.find(booked.id), now: Time.current).call[:payment].values_at(:line, :credit_left) }
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
      Lessons::CancelByStudent.new(sarah, booked, scope: "this_lesson", now: now).call
      assert_equal [ "Sarah's 1 h of credit didn't come back, because the bank took back the payment for it", nil ], coach_reads.call

      dispute(purchase, "CHARGEBACK", "WON", at: now + 1.day)
      assert_equal 600, balance
      # Nothing was left right after the cancellation, but this hour can be booked with again: what is left now is said instead.
      assert_equal [ "1 credit refunded", "Sarah has 10 h of tennis credit left, expires 30 Nov 2027" ], coach_reads.call
      dispute(purchase, "CHARGEBACK", "LOST", at: now + 2.days)
      assert_equal [ "Sarah's 1 h of credit didn't come back, because the bank took back the payment for it", nil ], coach_reads.call
    end

    test "cancelled while the bank has the money of half its credit: the coach reads what came back and what didn't" do
      purchase = buy
      booked = book("2026-12-20 10:00")
      CreditUse.where(lesson: booked).sole.update!(minutes: 30)
      give_credit(sarah, 30, expires_on: Date.new(2027, 6, 1)).credit_uses.create!(lesson: booked, minutes: 30, status: "reserved")
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
      Lessons::CancelByStudent.new(sarah, booked, scope: "this_lesson", now: now).call
      assert_equal "0.5 credits refunded, 0.5 left, the other 30 min didn't come back, because the bank took back the payment for it",
                   Coach::LessonDetails.new(daniel, Lesson.find(booked.id), now: Time.current).call[:payment][:line]
    end

    test "cancelled while the bank has the money of half its credit, and the other half has expired: the coach reads both" do
      purchase = buy
      booked = book("2026-12-20 10:00")
      CreditUse.where(lesson: booked).sole.update!(minutes: 30)
      give_credit(sarah, 30, expires_on: Date.new(2026, 12, 11)).credit_uses.create!(lesson: booked, minutes: 30, status: "reserved")
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
      Lessons::CancelByStudent.new(sarah, booked, scope: "this_lesson", now: now).call
      assert_equal "Sarah's 30 min of credit has expired, the other 30 min didn't come back, because the bank took back the payment for it",
                   Coach::LessonDetails.new(daniel, Lesson.find(booked.id), now: Time.current).call[:payment][:line]
    end

    test "disputed and won after the lesson was cancelled: what was left right after the cancellation is still true" do
      purchase = buy
      booked = book("2026-12-20 10:00")
      travel_to now
      Lessons::CancelByStudent.new(sarah, booked, scope: "this_lesson", now: now).call
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE", at: now + 1.day)
      dispute(purchase, "CHARGEBACK", "WON", at: now + 2.days)
      assert_equal "1 credit refunded, 10 left", Coach::LessonDetails.new(daniel, Lesson.find(booked.id), now: Time.current).call[:payment][:line]
    end

    # The line above a cancelled lesson's rows, its Payment row and what History says, as someone reads them now.
    def reads(lesson, user = sarah)
      lesson = Lesson.find(lesson.id)
      payment = Student::PaymentLine.new(lesson, user)
      [ Student::LessonPage.new(lesson, user, now: Time.current).intro, payment.call, payment.short ]
    end

    test "a lesson cancelled while the bank has the money: who paid reads where the credit is, and once HiCoach wins, that it is back" do
      purchase = buy
      booked = book("2026-12-20 10:00")
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
      Lessons::CancelByStudent.new(sarah, booked, scope: "this_lesson", now: now).call
      gone = "Your 1 h of unused credit can't be booked: your bank took back the payment for the package."
      assert_equal "You cancelled this lesson on Sat 12 Dec. Nothing is charged. #{gone}", reads(booked).first

      # Once the lesson's time is past, the page has a Payment row, and that says it.
      travel_to t("2026-12-20 11:01")
      assert_equal [ "You cancelled this lesson on Sat 12 Dec. Nothing is charged.", "Nothing charged. #{gone}", "Cancelled" ], reads(booked)

      # Nothing was left right after the cancellation, but this hour can be booked with again.
      dispute(purchase, "CHARGEBACK", "WON", at: t("2026-12-21 09:00"))
      assert_equal 600, balance
      assert_equal [ "You cancelled this lesson on Sat 12 Dec. Nothing is charged. 1 credit refunded.", "1 credit refunded", "Cancelled. 1 credit refunded" ], reads(booked)
    end

    test "the other parent reads no more about the bank or the credit of who paid than before" do
      purchase = buy
      booked = book("2026-12-20 10:00")
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
      Lessons::CancelByStudent.new(sarah, booked, scope: "this_lesson", now: now).call
      had = [ "Sarah cancelled this lesson on Sat 12 Dec. Nothing is charged.", "Nothing charged", "Cancelled" ]
      assert_equal had, reads(booked, users(:priya))
      travel_to t("2026-12-20 11:01")
      assert_equal had, reads(booked, users(:priya))
      dispute(purchase, "CHARGEBACK", "WON", at: t("2026-12-21 09:00"))
      assert_equal [ "Sarah cancelled this lesson on Sat 12 Dec. Nothing is charged. 1 of Sarah's credits refunded.", "1 of Sarah's credits refunded",
                     "Cancelled. 1 of Sarah's credits refunded" ], reads(booked, users(:priya))
    end

    test "cancelled while the bank has the money of half its credit: who paid reads what came back and what didn't" do
      purchase = buy
      booked = book("2026-12-20 10:00")
      CreditUse.where(lesson: booked).sole.update!(minutes: 30)
      give_credit(sarah, 30, expires_on: Date.new(2027, 6, 1)).credit_uses.create!(lesson: booked, minutes: 30, status: "reserved")
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
      Lessons::CancelByStudent.new(sarah, booked, scope: "this_lesson", now: now).call
      gone = "Your 30 min of unused credit can't be booked: your bank took back the payment for the package."
      assert_equal "You cancelled this lesson on Sat 12 Dec. Nothing is charged. 0.5 credits refunded, 0.5 left. #{gone}", reads(booked).first
      travel_to t("2026-12-20 11:01")
      assert_equal [ "0.5 credits refunded, 0.5 left. #{gone}", "Cancelled. 0.5 credits refunded, 0.5 left" ], reads(booked).drop(1)
      dispute(purchase, "CHARGEBACK", "WON", at: t("2026-12-21 09:00"))
      assert_equal [ "1 credit refunded", "Cancelled. 1 credit refunded" ], reads(booked).drop(1)
    end

    test "disputed and won after the lesson was cancelled: who paid still reads what was left right after it" do
      purchase = buy
      booked = book("2026-12-20 10:00")
      travel_to now
      Lessons::CancelByStudent.new(sarah, booked, scope: "this_lesson", now: now).call
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE", at: now + 1.day)
      dispute(purchase, "CHARGEBACK", "WON", at: now + 2.days)
      assert_equal [ "You cancelled this lesson on Sat 12 Dec. Nothing is charged. 1 credit refunded, 10 left.", "1 credit refunded, 10 left",
                     "Cancelled. 1 credit refunded, 10 left" ], reads(booked)
    end

    test "the cancel page promises no credit the dispute takes as it comes free" do
      purchase = buy
      booked = book("2026-12-20 10:00")
      cost = -> { Student::CancelPage.new(booked.reload, scope: "this_lesson", now: Time.current, user: sarah).intro_lines.first }
      travel_to now
      assert_match(/\ANothing is charged\. Your 1 h of credit comes back, and still expires on /, cost.call)
      dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
      assert_equal "Nothing is charged.", cost.call
      Lessons::CancelByStudent.new(sarah, booked, scope: "this_lesson", now: now).call
      assert_equal 0, balance
    end
  end
end
