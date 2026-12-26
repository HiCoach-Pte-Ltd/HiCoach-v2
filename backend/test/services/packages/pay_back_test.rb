require "test_helper"

# A coach HiCoach removes pays back the package credit their students haven't used (spec, "A coach
# who leaves" and "Package money"). Sarah Koh bought Daniel's 10 hours of tennis for S$955 on Tue
# 1 Dec 2026: the fee is S$39.88, leaving S$915.12, so an hour of the credit is worth S$91.51 and the
# 2 cents the rounding leaves go with the last of it. Staff remove Daniel on Sat 12 Dec.
module Packages
  class PayBackTest < ActiveJob::TestCase
    def now = t("2026-12-12 08:45")
    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)
    def lisa = users(:lisa)
    def nina = users(:nina)

    setup do
      @fake = Payments::Fake.new
      Payments.gateway = @fake
      StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true)
    end
    teardown { Payments.gateway = nil }

    # Bought through Airwallex's form, as Packages::Buy takes it.
    def buy(payer = sarah, payout: "per_lesson", coach: daniel, at: "2026-12-01 10:00", **package)
      travel_to t(at)
      package = Package.create!({ coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: payout }.merge(package))
      run = Buy.new(PackageLink.create!(coach_profile: coach, package: package), payer, now: Time.current)
      intent_id = run.start[:intent_id]
      @fake.approve(intent_id)
      run.finish(intent_id)
    end

    def book(from, learner: :sarah_koh, hours: 1, **more) = create_confirmed(learner: learner, starts_at: t(from), ends_at: t(from) + hours.hours, **more)

    # A lesson of Sarah's that was taught and paid with her credit.
    def play(from, **more)
      travel_to t(from) - 1.day
      lesson = book(from, **more)
      travel_to lesson.ends_at
      lesson.update!(status: "completed")
    end

    def remove(coach = daniel, at: now)
      travel_to at
      Admin::CoachRemovals.remove(coach, reason: "Stopped answering students", by: nina, now: Time.current)
    end

    def refunds(purchase) = CardRefund.where(package_purchase: purchase).order(:created_at)
    def sent = @fake.refunds.values.map { _1.values_at(:intent_id, :amount_cents) }
    def wallet(coach = daniel) = Coach::Wallet.available_cents(coach, Time.current)
    def taken_off(purchase) = CoachEarning.where(package_purchase: purchase, source: "package_paid_back").pluck(:amount_cents)
    def told(user) = Notification.where(user: user, kind: "package_paid_back")
    def send_refunds = perform_enqueued_jobs(only: CardRefundsJob)

    test "Paid per lesson, partly used: the money still held for the unused credit goes back, and none of it reaches the coach" do
      purchase = buy
      %w[2026-12-02 2026-12-03 2026-12-04].each { play("#{_1} 13:00") }
      assert_equal [ 27_453, 91_512 ], [ purchase.reload.paid_out_cents, purchase.coach_cents ]
      travel_to now
      before = wallet + Coach::Wallet.pending_earnings(daniel, now).sum(:amount_cents)

      plan = Admin::CoachRemovals.plan(daniel, now: now)
      assert_equal [ [ sarah, 420, 64_059 ] ], plan.rows.map { [ _1.payer, _1.minutes, _1.cents ] }
      assert_equal [ 64_059, 0, 0 ], [ plan.cents, plan.wallet_cents, plan.short_cents ]
      assert_empty refunds(purchase), "looking changes nothing"

      remove
      send_refunds

      # 7 unused hours: S$915.12 less the 3 hours the coach was paid, the rounding's 2 cents with it.
      refund = refunds(purchase).sole
      assert_equal [ 64_059, "sent", purchase.intent_id ], [ refund.amount_cents, refund.status, refund.intent_id ]
      assert_equal [ [ purchase.intent_id, 64_059 ] ], sent
      assert_equal [ 0, 64_059, now ], [ purchase.credit_batch.reload.left_minutes, purchase.reload.paid_back_cents, purchase.settled_at ]
      assert_equal 91_512, purchase.paid_out_cents + purchase.paid_back_cents
      # HiCoach's fee of S$39.88 is not returned: the student got back less than the unused share of the price.
      assert_operator refund.amount_cents, :<, 95_500 * 7 / 10
      # The money was HiCoach's to hold: nothing comes off the wallet, and nothing more ever goes in.
      assert_empty taken_off(purchase)
      assert_equal before, wallet + Coach::Wallet.pending_earnings(daniel, now).sum(:amount_cents)
      Earn.expired(now: t("2028-01-01 01:00"))
      assert_equal 3, CoachEarning.where(package_purchase: purchase).count

      notice = told(sarah).sole
      assert_equal [ "Daniel is no longer on HiCoach",
                     "Daniel is no longer on HiCoach, so your 7 h of tennis credit with Daniel can't be used. S$640.59 is going back " \
                     "to the card you paid with: what that credit was worth, without HiCoach's fee. It can take a few days to show.",
                     "/my/packages" ],
                   Push::Words.new(notice).message.then { [ _1.title, _1.body, _1.address ] }
      assert_equal "student", notice.side
      assert_empty Notification.where(user: daniel.user, kind: "package_paid_back")
      assert Credits.balance(payer_id: sarah.id, coach_profile_id: daniel.id, sport_id: sports(:tennis).id, now: now).none?
    end

    test "Paid upfront, with a lesson booked: the lesson is cancelled, its credit counts as unused, and the value comes off the wallet" do
      purchase = buy(payout: "upfront")
      %w[2026-12-02 2026-12-03].each { play("#{_1} 13:00") }
      travel_to now
      booked = book("2026-12-15 13:00")
      assert_equal [ 60, 420 ], [ booked.reload.reserved_credit_minutes, purchase.credit_batch.reload.left_minutes ]
      before = wallet

      # 8 hours: the 7 free ones and the hour the booked lesson holds. The coach keeps 2 hours' value.
      plan = Admin::CoachRemovals.plan(daniel, now: now)
      assert_equal [ [ 480, 73_210 ] ], plan.rows.map { [ _1.minutes, _1.cents ] }
      assert_equal [ 73_210, 73_210, 0 ], [ plan.cents, plan.wallet_cents, plan.short_cents ]

      remove
      send_refunds

      assert_equal [ "cancelled", "account_switched_off" ], [ booked.reload.status, booked.cancellation.reason ]
      assert_equal [ [ purchase.intent_id, 73_210 ] ], sent
      assert_equal [ -73_210 ], taken_off(purchase)
      assert_equal before - 73_210, wallet
      assert_equal 0, purchase.credit_batch.reload.left_minutes
      assert_equal "Unused package credit paid back, Sarah Koh", Coach::Wallet.new(daniel, now: now).call[:earnings].first[:title]
      assert_equal 73_210, told(sarah).sole.data["amount_cents"]
    end

    test "all of an upfront package unused: everything the coach received goes back, never HiCoach's fee" do
      purchase = buy(payout: "upfront")
      travel_to now
      year = -> { Coach::IncomeStatement.new(daniel, year: "2026", now: Time.current).then { [ _1.paid, _1.fee, _1.received ] } }
      spent = -> { Admin::Students::Page.new(sarah, now: Time.current).spent_cents }
      paid, fee, received = year.call
      assert_equal 95_500, spent.call

      remove
      assert_equal [ 91_512 ], refunds(purchase).pluck(:amount_cents)
      assert_equal [ -91_512 ], taken_off(purchase)
      assert_equal 3_988, purchase.charged_cents - refunds(purchase).sum(:amount_cents)
      # The year's statement: the student paid S$915.12 less, the coach received that much less, and HiCoach's fee stands.
      assert_equal [ paid - 91_512, fee, received - 91_512 ], year.call
      assert_equal 3_988, spent.call
    end

    test "removing twice, paying back twice and running the jobs twice pays once" do
      purchase = buy(payout: "upfront")
      remove
      error = assert_raises(Admin::Refused) { remove }
      assert_equal "Daniel Reyes is already removed.", error.message
      2.times do
        PayBack.call(daniel, now: Time.current)
        LapseRequestsJob.perform_now
        CardRefundsJob.perform_now
      end
      send_refunds

      assert_equal [ [ purchase.intent_id, 91_512 ] ], sent
      assert_equal [ 91_512 ], refunds(purchase).pluck(:amount_cents)
      assert_equal [ -91_512 ], taken_off(purchase)
      assert_equal 1, told(sarah).count
    end

    test "Airwallex down: the removal stands, and the refund is sent once when it answers again, even if an answer is lost" do
      purchase = buy
      @fake.down = true
      remove
      send_refunds
      assert_equal [ "starting", 0 ], [ refunds(purchase).sole.status, purchase.credit_batch.reload.left_minutes ]
      assert_empty sent
      assert daniel.reload.removed_at

      CardRefundsJob.perform_now
      assert_equal "starting", refunds(purchase).sole.status

      @fake.down = false
      @fake.lose_answer = true
      CardRefundsJob.perform_now
      assert_equal "starting", refunds(purchase).sole.status
      @fake.lose_answer = false
      2.times { CardRefundsJob.perform_now }
      assert_equal "sent", refunds(purchase).sole.status
      assert_equal [ [ purchase.intent_id, 91_512 ] ], sent

      @fake.refund_becomes(refunds(purchase).sole.airwallex_id, "SETTLED")
      CardRefundsJob.perform_now
      assert_equal "done", refunds(purchase).sole.status
    end

    test "a refund Airwallex refuses is failed for staff to send again, and is then sent once" do
      purchase = buy
      @fake.refuse_refund = true
      remove
      send_refunds
      refund = refunds(purchase).sole
      assert_equal [ "failed", "Airwallex wouldn't make the refund (refused)" ], [ refund.status, refund.failure_reason ]
      not_sent = -> { Notification.where(kind: "refund_failed").map { [ _1.user, _1.title, _1.body, Push::Words.for(_1).address ] } }
      once = [ [ sarah, "Refund didn't go through",
                 "S$915.12 for what wasn't used of your 10 hours of tennis with Daniel couldn't be sent back to the card you paid with. HiCoach sorts that out.", "/my/packages" ] ]
      assert_equal once, not_sent.call

      @fake.refuse_refund = false
      Payments::SendRefund.again!(refund, by: nina)
      send_refunds
      assert_equal "sent", refund.reload.status
      assert_equal [ [ purchase.intent_id, 91_512 ] ], sent
      @fake.refund_becomes(refund.airwallex_id, "FAILED", failure_reason: "insufficient balance")
      CardRefundsJob.perform_now
      assert_equal [ "failed", once ], [ refund.reload.status, not_sent.call ], "not told again when it fails again"

      Payments::SendRefund.again!(refund, by: nina)
      send_refunds
      @fake.refund_becomes(refund.reload.airwallex_id, "SETTLED")
      CardRefundsJob.perform_now
      notice = Notification.where(kind: "refund_sent").sole
      assert_equal [ "done", sarah, "Refund sent",
                     "S$915.12 for what wasn't used of your 10 hours of tennis with Daniel was sent back to the card you paid with after all. It can take a few days to show.",
                     "/my/packages" ], [ refund.reload.status, notice.user, notice.title, notice.body, Push::Words.for(notice).address ]
    end

    # --- Her bank has the payment, or asks about it ---

    DUE = "S$640.59 is due to you: what that credit was worth, without HiCoach's fee. It can't go back to your card while your bank " \
          "looks at your dispute of this payment. We tell you when that changes.".freeze
    MONEY = "S$640.59 for your 7 h of tennis credit with Daniel".freeze

    # Sarah used 3 of the 10 hours, her bank asks about the payment (or has part of it), and Daniel is removed.
    def removed_while_disputed(stage: "RFI", status: "REQUIRES_RESPONSE", cents: 95_500)
      purchase = buy(payout: "upfront")
      %w[2026-12-02 2026-12-03 2026-12-04].each { play("#{_1} 13:00") }
      travel_to now - 1.hour
      bank(purchase, stage, status, cents)
      remove
      send_refunds
      purchase
    end

    def bank(purchase, stage, status, cents = 95_500, id: "dst_1")
      @fake.dispute_becomes(id, intent_id: purchase.intent_id, stage: stage, status: status, amount_cents: cents)
      Payments::Chargeback.new(id, now: Time.current).call
    end

    def later(time = 1.day, &) = travel_to(Time.current + time, &)
    def heard = told(sarah).order(:created_at).map { Push::Words.new(_1).message.body }
    def send_again(refund)
      Payments::SendRefund.again!(refund, by: nina)
      CardRefundsJob.perform_now
    end

    test "her bank asks about the payment: she reads that the money waits, staff send it once the bank drops it, and she is told then" do
      purchase = removed_while_disputed
      refund = refunds(purchase).sole
      assert_equal [ "failed", 64_059, [ -64_059 ] ], [ refund.status, refund.amount_cents, taken_off(purchase) ]
      assert_empty sent
      assert_empty Notification.where(kind: "refund_failed"), "one notice of it, not two"
      assert_equal [ "Daniel is no longer on HiCoach, so your 7 h of tennis credit with Daniel can't be used. #{DUE}" ], heard
      assert_includes CardRefund.waiting_for_staff, refund, "staff read it on Disagreements"

      later
      3.times { CardRefundsJob.perform_now }
      assert_raises(Admin::Refused) { Payments::SendRefund.again!(refund, by: nina) }
      bank(purchase, "RFI", "REVERSED")
      CardRefundsJob.perform_now
      assert_equal [ [], 1 ], [ sent, heard.size ], "it isn't sent by itself, so she isn't told that it is"

      later
      send_again(refund.reload)
      2.times { CardRefundsJob.perform_now }
      assert_equal [ [ purchase.intent_id, 64_059 ] ], sent
      assert_equal [ "#{MONEY} is going back to the card you paid with. It can take a few days to show." ], heard.drop(1)
      assert_equal [ "Money for your credit with Daniel", "/my/packages" ], Push::Words.new(told(sarah).order(:created_at).last).message.then { [ _1.title, _1.address ] }
    end

    test "her bank drops it and Airwallex then refuses the refund: she is told that it couldn't be sent, once" do
      purchase = removed_while_disputed
      later
      bank(purchase, "RFI", "REVERSED")
      @fake.refuse_refund = true
      2.times { send_again(refunds(purchase).sole) }
      assert_equal [ "S$640.59 for what wasn't used of your 10 hours of tennis with Daniel couldn't be sent back to the card you paid with. HiCoach sorts that out." ],
                   Notification.where(user: sarah, kind: "refund_failed").map(&:body)
      assert_equal [ 1, [] ], [ heard.size, sent ]
    end

    test "her bank gives her the whole payment: she is told that HiCoach sends nothing as well, once" do
      purchase = removed_while_disputed
      later
      bank(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
      assert_equal 1, heard.size, "the bank can still give it back to HiCoach"
      later
      2.times { bank(purchase, "CHARGEBACK", "LOST") }
      assert_equal [ "Your bank gave you back the S$955 you paid, so the #{MONEY} isn't sent as well." ], heard.drop(1)

      later
      Payments::SendRefund.by_hand!(refunds(purchase).sole, note: "The bank paid all of it.", hicoach_paid_cents: 0, by: nina, now: Time.current)
      assert_equal [ 2, [] ], [ heard.size, sent ]
      # The bank gave S$955, of which Sarah owes the 3 hours she used: S$640.59 and HiCoach's fee are what is left.
      assert_equal 95_500 - 64_059 - 3_988, UnpaidCharge.find_by!(package_purchase: purchase).amount_cents
      # Daniel received S$915.12 and gave back S$640.59: the dispute took nothing more.
      assert_equal 27_453, CoachEarning.where(package_purchase: purchase).sum(:amount_cents)
    end

    # M221: S$500 and S$455 count as the S$955 at once.
    test "her bank gives her the whole payment in two parts: she reads that it is all back once it has given both" do
      purchase = removed_while_disputed(stage: "CHARGEBACK", status: "LOST", cents: 50_000)
      assert_match(/Your bank gave you S\$500 of this payment back, so HiCoach first checks what is still due to you\. We tell you then\.\z/, heard.sole)
      assert_empty UnpaidCharge.where(package_purchase: purchase)

      later
      2.times { bank(purchase, "CHARGEBACK", "LOST", 45_500, id: "dst_2") }
      assert_equal [ "Your bank gave you back the S$955 you paid, so the #{MONEY} isn't sent as well." ], heard.drop(1)
      # As when the bank takes it all at once: she owes the 3 hours she used, and Daniel gives back nothing more.
      assert_equal 95_500 - 64_059 - 3_988, UnpaidCharge.find_by!(package_purchase: purchase).amount_cents
      assert_equal 27_453, CoachEarning.where(package_purchase: purchase).sum(:amount_cents)
      assert_empty sent
    end

    test "her bank gives her S$300, S$400 and S$400 more: the sum she reads never goes down, and staff never read more than she paid" do
      purchase = removed_while_disputed(stage: "CHARGEBACK", status: "LOST", cents: 30_000)
      %w[dst_2 dst_3].each { |id| later; bank(purchase, "CHARGEBACK", "LOST", 40_000, id: id) }
      # The S$1,100 of the three is more than S$955, so two of them may be the same money.
      assert_equal %w[S$300 S$700 S$800], heard.map { _1[/Your bank gave you (S\$\d+) of this payment back/, 1] }
      assert_match(/\AThe bank gave Sarah S\$800 of this payment back, so /, Payments::Chargeback.why_no_refund(purchase.card_refunds.sole))
    end

    # Airwallex can have the S$500 under two numbers.
    test "her bank's S$500 comes twice, under two numbers: she isn't told that all S$955 is back, and owes nothing for it" do
      purchase = removed_while_disputed(stage: "CHARGEBACK", status: "LOST", cents: 50_000)
      later
      bank(purchase, "PRE_ARBITRATION", "LOST", 50_000, id: "dst_2")
      assert_match(/\AThe bank gave Sarah S\$500 of this payment back, so /, Payments::Chargeback.why_no_refund(purchase.card_refunds.sole))
      assert_match(/Your bank gave you S\$500 of this payment back, so HiCoach first checks what is still due to you\. We tell you then\.\z/, heard.sole)
      assert_empty UnpaidCharge.where(package_purchase: purchase)
      assert_empty sent
    end

    # Sarah's card paid S$90 for a lesson before it, S$10 of it for the distance. She cancelled it in time, so S$80 is credit.
    def taken_early
      give_card(sarah)
      travel_to now
      lesson = book("2026-12-17 10:00", surcharge_cents: 1000, surcharge_km: 12)
      intent_id = Payments::Approval.new(lesson, sarah, now: now).start.fetch(:intent_id)
      @fake.approve(intent_id)
      @fake.intent_becomes(intent_id, "SUCCEEDED")
      Payments::Sync.new(CardPayment.find_by!(intent_id: intent_id), now: now).call
      Lessons::CancelByStudent.new(sarah, lesson.reload, scope: "this_lesson", now: now).call
      PackagePurchase.find_by!(intent_id: intent_id)
    end

    # The bank's disputes, each lost, a day apart. Yields after each.
    def bank_takes(purchase, amounts)
      amounts.each_with_index do |cents, at|
        later
        bank(purchase, "CHARGEBACK", "LOST", cents, id: "dst_#{at}")
        yield at
      end
    end

    # What staff read that the bank gave her, for a refund of this purchase.
    def staff_read(purchase)
      Payments::Chargeback.why_no_refund(CardRefund.new(package_purchase: purchase.reload, amount_cents: 1000))[/\AThe bank gave Sarah (S\$[\d.,]+) of this payment back/, 1]
    end

    test "S$90 taken early, S$80 of it credit, and Daniel is removed: S$50 and S$40 from her bank read as the S$90 at once" do
      [ [ 9000 ], [ 5000, 4000 ] ].each do |amounts|
        ActiveRecord::Base.transaction do
          purchase = taken_early
          assert_equal [ 8000, 9000 ], [ purchase.charged_cents, purchase.card_payment.charged_cents ]
          bank(purchase, "RFI", "REQUIRES_RESPONSE", 9000, id: "dst_0")
          remove(CoachProfile.find(daniel.id))
          send_refunds
          bank_takes(purchase, amounts) { nil }
          assert_match(/\AYour bank gave you back the S\$90 you paid, so the .+ isn't sent as well\.\z/, heard.last)
          assert_equal "S$90", staff_read(purchase)
          assert_empty sent
          raise ActiveRecord::Rollback
        end
      end
    end

    # Of a payment of 18 parts: what the bank takes, and what of it is known to be taken after each.
    TAKEN = { [ 18 ] => [ 18 ], [ 10, 8 ] => [ 10, 18 ], [ 10, 10, 8 ] => [ 10, 10, 18 ], [ 9, 9 ] => [ 9, 9 ], [ 17, 4 ] => [ 17, 17 ] }.freeze

    test "whatever parts the bank takes, for a package and for money taken early, with the coach here or removed: people read the same sum" do
      # The purchase, a part of its payment, and how many parts of it in one dispute take the credit.
      { package: [ -> { buy(price_cents: 90_000, payout: "upfront").tap { travel_to now } }, 5000, 18 ], early: [ -> { taken_early }, 500, 16 ] }.each do |kind, (bought, part, enough)|
        TAKEN.to_a.product([ false, true ]).each do |(parts, known), removed|
          ActiveRecord::Base.transaction do
            purchase = bought.call
            minutes = purchase.credit_batch.left_minutes
            if removed
              bank(purchase, "RFI", "REQUIRES_RESPONSE", part, id: "dst_0")
              remove(CoachProfile.find(daniel.id))
              send_refunds
            end
            bank_takes(purchase, parts.map { _1 * part }) do |at|
              where = "#{kind}, #{parts.first(at + 1)}, #{removed ? 'removed' : 'here'}"
              sum = Copy.money(known[at] * part)
              all = known[at] == 18 || parts.first(at + 1).max >= enough
              assert_equal sum, staff_read(purchase), where
              if removed
                assert_equal [ sum, all ], [ heard.last[/Your bank gave you (?:back the )?(S\$[\d.,]+)/, 1], heard.last.include?("isn't sent as well") ], where
              else
                assert_equal all ? 0 : minutes, purchase.credit_batch.reload.left_minutes, where
              end
            end
            assert_empty sent
            raise ActiveRecord::Rollback
          end
        end
      end
    end

    test "the bank's sum over every list of up to four parts: never above what it took or was paid, never less than before, all of it when parts make it up" do
      { package: [ PackagePurchase.new(charged_cents: 9000), 9000 ],
        early: [ PackagePurchase.new(charged_cents: 8000, card_payment: CardPayment.new(charged_cents: 9000)), 8000 ] }.each do |kind, (purchase, enough)|
        [ 1000, 2500, 4000, 4500, 5000, 8000, 9000 ].then { |all| (1..4).flat_map { all.repeated_permutation(_1).to_a } }.each do |parts|
          disputes = parts.map { CardDispute.new(amount_cents: _1) }
          sum = Chargeback.bank_cents(purchase, disputes)
          before = Chargeback.bank_cents(purchase, disputes[..-2])
          makes_it_up = (1..4).any? { |some| parts.uniq.combination(some).any? { _1.sum == 9000 } }
          assert_operator sum, :<=, [ parts.sum, 9000 ].min, "#{kind} #{parts}"
          assert_operator sum, :>=, [ before, parts.max ].max, "#{kind} #{parts}"
          assert_equal makes_it_up, sum == 9000, "#{kind} #{parts}"
          assert_equal makes_it_up || parts.max >= enough, Chargeback.whole?(purchase, disputes), "#{kind} #{parts}"
        end
      end
    end

    test "an enquiry that never ends: she is told once staff have settled it by hand" do
      purchase = removed_while_disputed
      later
      bank(purchase, "RFI", "EXPIRED")
      assert_equal 1, heard.size
      Payments::SendRefund.by_hand!(refunds(purchase).sole, note: "Refunded in Airwallex's web app.", hicoach_paid_cents: refunds(purchase).sole.amount_cents, by: nina, now: Time.current)
      assert_equal [ "#{MONEY} was settled another way. If you don't know how, message HiCoach on WhatsApp at #{WhatsappNumber.hicoach}." ], heard.drop(1)
      assert_empty sent
    end

    # HiCoach's refund for an accepted enquiry is made at Airwallex, so this one waits for staff, also once the bank took the
    # money and gave it back. It crashed here, so that nothing was put down and nobody was told.
    { "accepted" => [ %w[RFI ACCEPTED] ], "accepted, and a dispute after it won" => [ %w[RFI ACCEPTED], %w[CHARGEBACK WON] ] }.each do |what, steps|
      test "the bank's enquiry #{what}: her credit still goes back as money, which staff settle, and she is told" do
        purchase = buy
        %w[2026-12-02 2026-12-03 2026-12-04].each { play("#{_1} 13:00") }
        travel_to now - 1.hour
        steps.each { |stage, status| bank(purchase, stage, status) }
        planned = Admin::CoachRemovals.plan(daniel, now: now).cents
        remove
        send_refunds
        refund = refunds(purchase).sole
        assert_equal [ planned, "failed", 420, 0 ], [ refund.amount_cents, refund.status, purchase.credit_batch.reload.paid_back_minutes, purchase.credit_batch.left_minutes ]
        assert_empty [ *taken_off(purchase), *sent ]
        assert_match(/\AHiCoach accepted the bank's enquiry about this payment at Airwallex, and its refund is made there, so S\$[\d.]+ can't be sent from here: Sarah could get it twice\./,
                     Payments::Chargeback.why_no_refund(refund))
        assert_equal 1, heard.size
        assert_includes heard.sole, Copy.money(planned)

        later
        Payments::SendRefund.by_hand!(refund, note: "Sent by PayNow.", hicoach_paid_cents: planned, by: nina, now: Time.current)
        assert_match(/was settled another way/, heard.last)
        assert_empty Admin::CoachRemovals.plan(daniel, now: now).rows
      end
    end

    test "a refund for her package made before HiCoach accepted the enquiry: staff's page still says what to do with it" do
      purchase = removed_while_disputed
      bank(purchase, "RFI", "ACCEPTED")
      assert_includes Payments::Chargeback.why_no_refund(refunds(purchase).sole), "Check in Airwallex's web app that Sarah got it, or refund it there."
    end

    test "Airwallex made the refund after all when staff come to settle it: she is told that it is going back, not that it was settled" do
      purchase = buy(payout: "upfront")
      remove
      @fake.lose_answer = true
      send_refunds   # Airwallex makes it and its answer is lost
      @fake.lose_answer = false
      later(5.minutes)
      bank(purchase, "RFI", "REQUIRES_RESPONSE")
      @fake.stub(:find_refund, nil) { CardRefundsJob.perform_now }   # its list doesn't show it yet
      assert_match(/It can't go back to your card while your bank looks at/, heard.last)

      later
      bank(purchase, "RFI", "EXPIRED")
      refund = refunds(purchase).sole
      settle = -> { Payments::SendRefund.by_hand!(refund, note: "Sent by PayNow.", hicoach_paid_cents: refund.amount_cents, by: nina, now: Time.current) }
      @fake.stub(:find_refund, ->(*) { raise Payments::Unavailable, "down" }) { assert_raises(Admin::Refused, &settle) }
      assert_equal 2, heard.size, "nothing was marked, so nothing is told"
      assert_match(/\AAirwallex made this refund after all/, assert_raises(Admin::Refused, &settle).message)
      assert_nil refund.reload.settled_at
      assert_equal [ "S$915.12 for your 10 h of tennis credit with Daniel is going back to the card you paid with. It can take a few days to show." ], heard.drop(2)
      assert_equal 1, sent.size
    end

    test "her bank already gave her part of the payment: HiCoach checks what is still due, and nothing is sent by itself" do
      purchase = removed_while_disputed(stage: "CHARGEBACK", status: "LOST", cents: 20_000)
      assert_empty sent
      assert_equal [ "S$640.59 is due to you: what that credit was worth, without HiCoach's fee. Your bank gave you S$200 of this payment back, " \
                     "so HiCoach first checks what is still due to you. We tell you then." ], heard.map { _1.split("can't be used. ").last }
      Payments::SendRefund.by_hand!(refunds(purchase).sole, note: "Sent S$440.59 by PayNow.", hicoach_paid_cents: 44_059, by: nina, now: later { Time.current })
      assert_equal 2, told(sarah).count
    end

    test "her bank gives her part and later more: she is told the new sum, once" do
      purchase = removed_while_disputed(stage: "CHARGEBACK", status: "LOST", cents: 50_000)
      assert_includes heard.sole, "Your bank gave you S$500 of this payment back"
      later
      @fake.dispute_becomes("dst_2", intent_id: purchase.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: 20_000)
      2.times { Payments::Chargeback.new("dst_2", now: Time.current).call }
      assert_equal [ "#{MONEY} is due to you. Your bank gave you S$700 of this payment back, so HiCoach first checks what is still due to you. We tell you then." ],
                   heard.drop(1)
      assert_empty sent
    end

    test "a dispute that comes before Airwallex has the refund: what she read is put right" do
      purchase = buy(payout: "upfront")
      remove
      assert_includes heard.sole, "S$915.12 is going back to the card you paid with"
      later(5.minutes)
      bank(purchase, "RFI", "REQUIRES_RESPONSE")
      send_refunds
      assert_empty sent
      assert_equal [ "S$915.12 for your 10 h of tennis credit with Daniel is due to you. It can't go back to your card while your bank looks at " \
                     "your dispute of this payment. We tell you when that changes." ], heard.drop(1)
    end

    # The first refund got there without HiCoach hearing it, and somebody then gave the second one back in the web app.
    test "of two refunds one's answer is lost and the other is given back by hand: neither goes a second time" do
      purchase = buy
      first, second = 2.times.map { CardRefund.create!(package_purchase: purchase, amount_cents: 3600, status: "starting") }
      @fake.lose_answer = true
      assert_raises(Payments::Unavailable) { Payments::SendRefund.new(first).call }
      @fake.lose_answer = false
      assert_equal [ "starting", nil, 1 ], [ first.reload.status, first.airwallex_id, @fake.refunds.size ]
      @fake.refund_in_web_app(purchase.intent_id, 3600)
      assert_equal 3600, Payments::RefundedByHand.cents(purchase)

      Payments::SendRefund.new(second).call
      Payments::SendRefund.new(first).call
      assert_equal [ "sent", "failed", 7200 ], [ first.reload.status, second.reload.status, @fake.refunds.values.sum { _1[:amount_cents] } ]
      assert_empty Notification.where(kind: "refund_failed"), "the money is on the card already, so nobody reads that it couldn't be sent"
    end

    # --- Paid by PayNow, which Airwallex sends back for 90 days only ---

    TOO_LATE = "You paid by PayNow more than 90 days ago, so it may not be able to go back to that bank account. HiCoach is finding out how to send it to you. We tell you then.".freeze

    def paid_by_paynow(at:) = buy(at: at).tap { _1.update!(paynow: true) }
    def not_sent = Notification.where(kind: "refund_failed").map(&:body)

    test "paid by PayNow over 90 days ago: she reads that HiCoach is finding out how to send it, and hears it once it is settled" do
      purchase = paid_by_paynow(at: "2026-09-12 10:00")
      @fake.refuse_refund = true
      remove
      2.times { send_refunds }
      refund = refunds(purchase).sole
      assert_equal [ "failed", 91_512 ], [ refund.status, refund.amount_cents ]
      assert_equal [ "Daniel is no longer on HiCoach, so your 10 h of tennis credit with Daniel can't be used. S$915.12 is due to you: what that " \
                     "credit was worth, without HiCoach's fee. #{TOO_LATE}" ], heard
      assert_equal [ TOO_LATE, [] ], [ PaidBackMailer.paid_back(told(sarah).to_a).text_part.body.to_s.squish[/You paid.*?We tell you then\./], not_sent ]

      later
      Payments::SendRefund.by_hand!(refund, note: "Sent by bank transfer.", hicoach_paid_cents: refund.amount_cents, by: nina, now: Time.current)
      assert_equal [ "S$915.12 for your 10 h of tennis credit with Daniel was settled another way. If you don't know how, message HiCoach on WhatsApp at #{WhatsappNumber.hicoach}." ],
                   heard.drop(1)
    end

    test "Airwallex sends PayNow money back after 90 days all the same: she is told that it is going back" do
      purchase = paid_by_paynow(at: "2026-09-12 10:00")
      remove
      later(5.minutes)
      send_refunds
      assert_equal [ [ purchase.intent_id, 91_512 ] ], sent
      assert_equal [ "S$915.12 for your 10 h of tennis credit with Daniel is going back to the bank account you paid from. It can take a few days to show." ], heard.drop(1)
    end

    test "PayNow within the 90 days, or a card at any time: it is going back, and one that fails says only that" do
      paid_by_paynow(at: "2026-09-15 10:00")
      remove
      assert_includes heard.sole, "S$915.12 is going back to the bank account you paid from"
      @fake.refuse_refund = true
      send_refunds
      assert_equal [ 1, [ "S$915.12 for what wasn't used of your 10 hours of tennis with Daniel couldn't be sent back to the bank account you paid from. HiCoach sorts that out." ] ], [ heard.size, not_sent ]
    end

    test "a refund that fails once her account is switched off says nothing more to her" do
      paid_by_paynow(at: "2026-09-14 10:00")
      remove
      send_refunds
      later(3.days)
      sarah.update_columns(switched_off_at: Time.current)
      @fake.refund_becomes(CardRefund.sole.airwallex_id, "FAILED", failure_reason: "too late")
      CardRefundsJob.perform_now
      assert_equal [ "failed", 1 ], [ CardRefund.sole.status, heard.size ]
    end

    test "a card payment of over 90 days ago isn't PayNow: it is going back" do
      buy(at: "2026-09-01 10:00")
      remove
      assert_includes heard.sole, "S$915.12 is going back to the card you paid with"
    end

    test "it is sent on the 89th day and comes back failed after the 90th: what she read is put right, once" do
      purchase = paid_by_paynow(at: "2026-09-14 10:00")
      remove
      send_refunds
      later(3.days)
      @fake.refund_becomes(refunds(purchase).sole.airwallex_id, "FAILED", failure_reason: "too late")
      2.times { CardRefundsJob.perform_now }
      assert_equal [ [ "S$915.12 for your 10 h of tennis credit with Daniel is due to you. #{TOO_LATE}" ], [] ], [ heard.drop(1), not_sent ]
    end

    test "a wallet with less than the credit is worth: the student still gets all of it, HiCoach pays the rest and the coach owes it" do
      mei = coach_profiles(:mei)
      purchase = buy(payout: "upfront", coach: mei)
      assert_equal 91_512, wallet(mei)
      # Mei has been paid S$600 of it, and asked for the rest on Friday.
      paid = Withdrawal.create!(coach_profile: mei, amount_cents: 60_000, requested_at: t("2026-12-02 10:00"), paid_on: Date.new(2026, 12, 6), status: "paid")
      asked = Withdrawal.create!(coach_profile: mei, amount_cents: 31_512, requested_at: t("2026-12-11 10:00"), paid_on: Date.new(2026, 12, 13))
      travel_to now
      assert_equal [ 91_512, 60_000 ], Admin::CoachRemovals.plan(mei, now: now).then { [ _1.wallet_cents, _1.short_cents ] }

      remove(mei)
      send_refunds

      assert_equal [ [ purchase.intent_id, 91_512 ] ], sent
      assert_equal [ -91_512 ], taken_off(purchase)
      # The withdrawal not yet sent is used up first; what was already paid out is owed.
      assert_not Withdrawal.exists?(asked.id)
      assert paid.reload
      assert_equal(-60_000, wallet(mei))
      assert_equal "You owe S$600 for a payment a student gets back. It comes off your next earnings, and you can withdraw again once it's cleared.",
                   Coach::Wallet.new(mei, now: now).call[:owed_line]

      # If she comes back, her next earnings make it up before anything can be withdrawn.
      CoachEarning.create!(coach_profile: mei, source: "package_upfront", amount_cents: 70_000, earned_at: Time.current)
      assert_equal 10_000, wallet(mei)
    end

    test "Lisa paid for Chloe's package: the money goes back to Lisa's payment and Lisa is told, not Tom" do
      tom = User.create!(email: "tom@example.sg", name: "Tom Moh", roles: %w[parent])
      GuardianLink.create!(parent: tom, learner: learners(:chloe))
      give_card(tom)
      purchase = buy(lisa)
      play("2026-12-02 13:00", learner: :chloe, payer: lisa)
      assert_equal 540, purchase.credit_batch.reload.left_minutes

      remove
      send_refunds

      assert_equal lisa, refunds(purchase).sole.package_purchase.payer
      assert_equal [ [ purchase.intent_id, 82_361 ] ], sent
      assert_equal 1, told(lisa).count
      assert_empty told(tom)
    end

    test "a student whose own account is switched off still gets the money back, and is told nothing" do
      purchase = buy
      travel_to now
      Admin::AccountSwitches.off(sarah, reason: "Asked to be shut out", by: nina, now: Time.current)

      remove
      send_refunds

      assert_equal [ [ purchase.intent_id, 91_512 ] ], sent
      assert_empty Notification.where(user: sarah).where.not(kind: "package_bought_by_you")   # that one is from before
    end

    test "credit a lesson that has ended still holds stays with the lesson, and the coach is paid for exactly that" do
      purchase = buy
      play("2026-12-02 13:00", hours: 2)
      travel_to t("2026-12-10 08:00")
      ended = book("2026-12-11 13:00", hours: 1)
      assert_equal 60, ended.reload.reserved_credit_minutes
      assert_equal [ [ 420, 64_057 ] ], Admin::CoachRemovals.plan(daniel, now: now).rows.map { [ _1.minutes, _1.cents ] }, "what staff confirm"

      remove
      assert_equal "confirmed", ended.reload.status
      # 7 of the 10 hours are free; the hour of yesterday's lesson is not, so this isn't the last of the package.
      assert_equal [ 64_057 ], refunds(purchase).pluck(:amount_cents)
      assert_nil purchase.reload.settled_at

      ended.update!(status: "completed")
      # The lesson's hour finishes the package: the coach gets what is left, the rounding's cents with it.
      assert_equal [ 18_302, 9_153 ], CoachEarning.where(package_purchase: purchase).order(:earned_at).pluck(:amount_cents)
      assert_equal [ 91_512, true ], [ purchase.reload.paid_out_cents + purchase.paid_back_cents, purchase.settled? ]
    end

    test "a coach switched on again just before their students' credit is paid back: the students keep it, and no money moves" do
      purchase = buy(payout: "upfront")
      before = wallet
      assert_empty PayBack.call(daniel, now: now)
      assert_empty refunds(purchase)
      assert_equal [ 600, before ], [ purchase.credit_batch.reload.left_minutes, wallet ]
    end

    test "credit that comes back after the removal is paid back by the every-minute job" do
      purchase = buy(payout: "upfront")
      travel_to t("2026-12-10 08:00")
      ended = book("2026-12-11 13:00")
      remove
      assert_equal [ 82_361 ], refunds(purchase).pluck(:amount_cents)

      # The lesson turns out not to count (the coach didn't show up): its hour goes back to the batch.
      ended.update!(status: "declined")
      assert_equal 60, purchase.credit_batch.reload.left_minutes
      travel_to now + 1.minute
      2.times { LapseRequestsJob.perform_now }
      send_refunds

      assert_equal [ 82_361, 9_151 ], refunds(purchase).pluck(:amount_cents)
      assert_equal [ -82_361, -9_151 ], taken_off(purchase).sort
      assert_equal [ 0, 91_512 ], [ purchase.credit_batch.reload.left_minutes, purchase.reload.paid_back_cents ]
      assert_equal [ [ purchase.intent_id, 9_151 ], [ purchase.intent_id, 82_361 ] ], sent.sort
    end

    test "not paid back: credit past its last day, and credit with no package payment behind it, which staff are shown" do
      expired = buy(at: "2026-11-02 10:00", expiry_weeks: 4)
      weather = give_credit(sarah, 60, source: "weather", lesson: lessons(:priya_done))
      old = give_credit(lisa, 120)
      travel_to now
      assert_operator expired.credit_batch.expires_on, :<, now.to_date

      plan = Admin::CoachRemovals.plan(daniel, now: now)
      assert_empty plan.rows
      assert_equal [ [ old, 120 ], [ weather, 60 ] ].to_set, plan.left_out.to_set

      remove
      assert_empty CardRefund.all
      assert_equal [ 600, 60, 120 ], [ expired.credit_batch, weather, old ].map { _1.reload.left_minutes }
      # Expired credit of a "Paid per lesson" package is the coach's, as always.
      Earn.expired(now: Time.current)
      assert_equal [ 91_512 ], CoachEarning.where(package_purchase: expired).pluck(:amount_cents)
    end

    # The simulation's case (seed 211): 3 hours for S$419.26. HiCoach's fee is S$17.10, so S$402.16 is the coach's, S$134.05 an hour and 1 cent over.
    def three_hours(payout: "per_lesson")
      buy(at: "2026-11-02 10:00", hours: 3, price_cents: 41_926, expiry_weeks: 4, payout: payout).tap { assert_equal 40_216, _1.coach_cents }
    end

    def expired_pay(purchase) = CoachEarning.where(package_purchase: purchase, source: "package_credit_expired").sum(:amount_cents)

    # Everything that runs by itself, twice.
    def jobs
      2.times { [ LapseRequestsJob, PackageCreditsJob ].each(&:perform_now) }
      send_refunds
    end

    test "booked in time, and past its last day when the removal cancels the lessons: the student gets it back, and the coach nothing" do
      purchase = three_hours
      %w[2026-12-14 2026-12-15 2026-12-16].each { book("#{_1} 13:00") }
      travel_to now
      assert_operator purchase.credit_batch.reload.expires_on, :<, now.to_date
      PackageCreditsJob.perform_now
      assert_equal [ [ 180, 40_216 ] ], Admin::CoachRemovals.plan(daniel, now: now).rows.map { [ _1.minutes, _1.cents ] }

      remove
      jobs
      assert_equal [ [ purchase.intent_id, 40_216 ] ], sent
      assert_equal [ 40_216, 0, 0 ], [ purchase.reload.paid_back_cents, purchase.paid_out_cents, expired_pay(purchase) ]
      assert_predicate purchase, :settled?
      assert_equal [ 180, 40_216 ], told(sarah).sole.data.values_at("minutes", "amount_cents")
      assert_empty Admin::CoachRemovals.plan(daniel, now: now).rows
    end

    # What the notice of a lesson HiCoach cancelled says of its credit, as it was sent, and what the lesson's page says now.
    def said_of_credit(lesson)
      notice = Notification.where(user: sarah, kind: "lesson_cancelled_account_off", lesson: lesson).sole
      [ Push::Words.new(notice).message.body, Student::LessonPage.new(lesson.reload, sarah, now: Time.current).intro ].map { _1[/Your 1 h of credit.*/] }
    end

    # Beside "S$134.05 goes back to your card" the lesson mustn't say that its credit is lost.
    test "booked in time and paid back: neither the notice nor the lesson's page says that the hour doesn't come back" do
      three_hours
      lesson = book("2026-12-14 13:00")
      remove
      assert_equal [ nil, nil ], said_of_credit(lesson)
      jobs
      assert_equal [ nil, nil ], said_of_credit(lesson)
      assert_equal 60, told(sarah).sole.data["minutes"]
    end

    test "only switched off, the hour is gone and both say so; removed later, the page no longer does" do
      three_hours
      lesson = book("2026-12-14 13:00")
      travel_to now
      Admin::AccountSwitches.off(daniel.user, reason: "Asked", by: nina, now: now)
      gone = "Your 1 h of credit for the lesson doesn't come back: it expired on 30 Nov."
      assert_equal [ gone, gone ], said_of_credit(lesson)
      remove(daniel.reload, at: now + 1.day)
      assert_equal [ gone, nil ], said_of_credit(lesson)
    end

    test "the same, Paid upfront: it comes off the wallet, and HiCoach pays what the wallet doesn't have" do
      purchase = three_hours(payout: "upfront")
      %w[2026-12-14 2026-12-15 2026-12-16].each { book("#{_1} 13:00") }
      travel_to now
      CoachEarning.create!(coach_profile: daniel, source: "chargeback", amount_cents: 10_216 - wallet, earned_at: now - 3.days)
      assert_equal 10_216, wallet
      plan = Admin::CoachRemovals.plan(daniel, now: now)
      assert_equal [ 40_216, 40_216, 30_000 ], [ plan.cents, plan.wallet_cents, plan.short_cents ]

      remove
      jobs
      assert_equal [ [ purchase.intent_id, 40_216 ] ], sent
      assert_equal [ [ -40_216 ], -30_000 ], [ taken_off(purchase), wallet ]
    end

    # The cent the rounding leaves goes with the last of the credit.
    { before: [ 13_406, 26_810 ], after: [ 13_405, 26_811 ] }.each do |when_paid, (back, coach)|
      test "partly booked, the coach paid for the rest #{when_paid} the removal: only the booked part goes back" do
        purchase = three_hours
        book("2026-12-14 13:00")
        travel_to now
        Earn.expired(now: now) if when_paid == :before
        remove
        jobs
        assert_equal [ [ purchase.intent_id, back ] ], sent
        assert_equal [ back, coach, coach ], [ purchase.reload.paid_back_cents, purchase.paid_out_cents, expired_pay(purchase) ]
      end
    end

    # Daniel keeps the cent that the rounding leaves in the last hour, "Paid per lesson".
    { "per_lesson" => 1, "upfront" => 0 }.each do |payout, kept|
      # emptied: Daniel had taken out all he had before the removal.
      { "" => 0, ", his wallet empty" => 1 }.each do |name, emptied|
        test "removed on the credit's last day (#{payout}#{name}), a lesson running that he didn't come to: its hour goes back too, once" do
          before = wallet
          purchase = buy(at: "2026-11-16 10:00", hours: 3, price_cents: 41_926, expiry_weeks: 4, payout: payout)
          assert_equal Date.new(2026, 12, 14), purchase.credit_batch.expires_on
          running = book("2026-12-14 08:30")
          book("2026-12-20 13:00")
          travel_to t("2026-12-14 08:46")
          NoShows::Report.new(sarah, running, now: Time.current).call
          had = emptied * wallet
          Withdrawal.create!(coach_profile: daniel, amount_cents: had, requested_at: t("2026-12-11 10:00"), paid_on: Date.new(2026, 12, 13), status: "paid") if had.positive?
          remove(at: t("2026-12-14 08:50"))
          jobs
          travel_to t("2026-12-15 00:01")
          NoShows::AcceptUnanswered.new(now: Time.current).call
          assert_equal "coach_no_show", running.reload.cancellation.reason
          travel 1.hour
          2.times { jobs }
          assert_equal [ 120, 40_216 - kept ], [ purchase.credit_batch.reload.paid_back_minutes, sent.sum(&:last) ]
          assert_equal kept, CoachEarning.where(package_purchase: purchase).sum(:amount_cents)
          # What Daniel had taken out before, he owes: HiCoach paid Sarah.
          assert_equal before + kept - had, wallet
          assert_empty PayBack.left_out(daniel, now: Time.current)
          assert_equal [ 60, 13_405 ], told(sarah).order(:created_at).last.data.values_at("minutes", "amount_cents")
          assert_empty Notification.where(user: sarah).map { _1.body.to_s }.grep(/can't be used: |comes back, to book/)
        end
      end
    end

    test "on the credit's last day staff see each student's credit once before they remove the coach" do
      buy(at: "2026-11-16 10:00", hours: 3, price_cents: 41_926, expiry_weeks: 4)
      book("2026-12-20 13:00")
      travel_to t("2026-12-14 09:00")
      assert_equal [ [ sarah, 180, 40_216 ] ], Admin::CoachRemovals.plan(daniel, now: Time.current).rows.map { [ _1.payer, _1.minutes, _1.cents ] }
    end

    test "a lesson that has started keeps its credit and pays the coach, and one the student had cancelled before stays the coach's" do
      purchase = three_hours
      cancelled = book("2026-12-13 13:00")
      started = book("2026-12-12 08:30")
      book("2026-12-14 13:00")
      travel_to now
      Lessons::CancelByStudent.new(sarah, cancelled, scope: "this_lesson", now: now).call
      remove
      assert_equal "confirmed", started.reload.status
      travel_to started.ends_at + 5.minutes
      CardChargesJob.perform_now
      jobs
      assert_equal [ [ purchase.intent_id, 13_405 ] ], sent
      assert_equal [ [ "package_credit_expired", 13_406 ], [ "package_credit_used", 13_405 ] ],
                   CoachEarning.where(package_purchase: purchase).pluck(:source, :amount_cents).sort
    end

    def dispute(purchase, stage, status)
      @fake.dispute_becomes("dst_1", intent_id: purchase.intent_id, stage: stage, status: status, amount_cents: 41_926)
      Payments::Chargeback.new("dst_1", now: Time.current).call
    end

    # A holiday cancelled the lesson, the coach was paid for its hour as expired, and then the lesson was on again
    # (Credits::Settle.still_booked). That pay is undone: the student gets the hour's value, off the wallet.
    { 1 => 13_405, 2 => 26_811 }.each do |booked, back|
      test "#{booked} booked, one of them paid as expired while a holiday had it: all of it goes back, that hour off the wallet" do
        purchase = three_hours
        lesson = book("2026-12-19 13:00")
        book("2026-12-20 13:00") if booked == 2
        travel_to now
        day = Date.new(2026, 12, 19)
        Holidays::Set.new(daniel, starts_on: day, ends_on: day, now: now).call
        jobs
        lesson.reload.cancellation.destroy!
        lesson.reload.update!(status: "confirmed")
        assert_equal 60, lesson.reload.reserved_credit_minutes
        plan = Admin::CoachRemovals.plan(daniel, now: now)
        assert_equal [ [ 60 * booked, back, 13_405 ] ], plan.rows.map { [ _1.minutes, _1.cents, _1.wallet_cents ] }

        remove
        jobs
        assert_equal [ [ purchase.intent_id, back ] ], sent
        assert_equal [ [ -13_405 ], 40_216 - back ], [ taken_off(purchase), CoachEarning.where(package_purchase: purchase).sum(:amount_cents) ]
        assert_equal [ 60 * booked, back ], told(sarah).sole.data.values_at("minutes", "amount_cents")
        assert_empty Admin::CoachRemovals.plan(daniel, now: now).rows
      end
    end

    test "removed, on again and removed again: the hour booked since goes back too, and nothing twice" do
      purchase = buy(at: "2026-11-02 10:00", hours: 3, price_cents: 41_926, expiry_weeks: 6)
      running = book("2026-12-10 10:00")
      remove(at: t("2026-12-10 10:15"))
      jobs
      assert_equal [ [ purchase.intent_id, 26_810 ] ], sent
      Admin::AccountSwitches.on(daniel.user, by: nina, now: Time.current)
      Cancellation.create!(lesson: running, reason: "coach", inside_window: false, cancelled_at: Time.current)
      running.reload.update!(status: "cancelled")
      assert_equal 60, book("2026-12-20 13:00").reload.reserved_credit_minutes
      remove(daniel.reload, at: t("2026-12-16 09:00"))
      jobs
      assert_equal [ [ purchase.intent_id, 13_406 ], [ purchase.intent_id, 26_810 ] ], sent.sort
      assert_equal 0, expired_pay(purchase)
    end

    # The bank takes the payment on 10 Dec. The last day is 14 Dec (6 weeks) or 30 Nov (4 weeks). Of 3 hours one is booked.
    # What goes to the card, and what the coach is paid, once the dispute is over.
    [ [ 6, "LOST", 0, 0 ], [ 6, "WON", 13_405, 26_811 ], [ 4, "LOST", 0, 26_810 ], [ 4, "WON", 13_406, 26_810 ] ].each do |weeks, result, back, coach|
      test "the bank had the payment at the removal, #{weeks} weeks of credit, #{result}: nothing goes back before it is over, or twice" do
        purchase = buy(at: "2026-11-02 10:00", hours: 3, price_cents: 41_926, expiry_weeks: weeks)
        book("2026-12-20 13:00")
        travel_to t("2026-12-10 10:00")
        jobs
        dispute(purchase, "CHARGEBACK", "REQUIRES_RESPONSE")
        remove(daniel.reload, at: t("2026-12-16 09:00"))
        jobs
        assert_empty [ *sent, *told(sarah), *Admin::CoachRemovals.plan(daniel, now: Time.current).rows ]

        dispute(purchase, "CHARGEBACK", result)
        jobs
        assert_equal [ back, coach ], [ sent.sum(&:last), expired_pay(purchase) ]
        assert_empty Admin::CoachRemovals.plan(daniel, now: Time.current).rows
      end
    end

    test "the hourly job runs while the removal cancels the lessons: the coach still isn't paid for them" do
      purchase = three_hours
      %w[2026-12-14 2026-12-15 2026-12-16].each { book("#{_1} 13:00") }
      travel_to now
      follow = SwitchedOff.method(:follow)
      SwitchedOff.stub(:follow, ->(user, now:) { follow.call(user, now: now).tap { PackageCreditsJob.perform_now } }) { remove }
      jobs
      assert_equal [ [ [ purchase.intent_id, 40_216 ] ], 0 ], [ sent, expired_pay(purchase) ]
    end

    test "only switched off, not removed: nothing changes, the credit past its last day is still the coach's" do
      purchase = three_hours
      book("2026-12-14 13:00")
      travel_to now
      Admin::AccountSwitches.off(daniel.user, reason: "Asked", by: nina, now: now)
      jobs
      assert_empty sent
      assert_equal 40_216, expired_pay(purchase)
    end

    # Staff press "Switch off" first. The hourly job pays the coach for the credit in between, and that comes off the wallet again.
    { "five minutes" => 5.minutes, "a month" => 30.days }.each do |name, later|
      # Per lesson, the cent the rounding leaves went to the coach with the last of the credit.
      { "per_lesson" => 13_405, "upfront" => 13_406 }.each do |payout, back|
        test "switched off and removed #{name} later (#{payout}): the hour booked in time goes back, one the student had cancelled before doesn't" do
          purchase = three_hours(payout: payout)
          cancelled = book("2026-12-13 13:00")
          book("2026-12-14 13:00")
          travel_to now
          Lessons::CancelByStudent.new(sarah, cancelled, scope: "this_lesson", now: now).call
          Admin::AccountSwitches.off(daniel.user, reason: "Asked", by: nina, now: now)
          jobs
          assert_empty sent
          assert_equal 40_216, CoachEarning.where(package_purchase: purchase).sum(:amount_cents)
          travel later
          plan = Admin::CoachRemovals.plan(daniel.reload, now: Time.current)
          assert_equal [ [ 60, back, back ] ], plan.rows.map { [ _1.minutes, _1.cents, _1.wallet_cents ] }
          remove(daniel, at: Time.current)
          jobs
          assert_equal [ [ purchase.intent_id, back ] ], sent
          assert_equal [ 60, [ -back ] ], [ purchase.credit_batch.reload.paid_back_minutes, taken_off(purchase) ]
        end
      end
    end

    test "switched off, on again and then removed: a lesson the first switch cancelled stays as it was, one booked since goes back" do
      purchase = buy(at: "2026-11-02 10:00", hours: 3, price_cents: 41_926, expiry_weeks: 6)
      book("2026-12-18 13:00")
      travel_to now
      Admin::AccountSwitches.off(daniel.user, reason: "Asked", by: nina, now: now)
      travel 5.minutes
      Admin::AccountSwitches.on(daniel.user, by: nina, now: Time.current)
      book("2026-12-20 13:00")
      travel_to t("2026-12-16 09:00")
      jobs
      assert_equal 26_810, expired_pay(purchase)
      remove(daniel.reload, at: Time.current)
      jobs
      assert_equal [ [ purchase.intent_id, 13_406 ] ], sent
      assert_equal 26_810, CoachEarning.where(package_purchase: purchase).sum(:amount_cents)
    end

    test "where payments are off nothing was paid, so the credit ends and no money moves" do
      Payments.gateway = nil
      travel_to t("2026-12-01 10:00")
      package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
      purchase = PackagePurchase.create!(package: package, coach_profile: daniel, sport: sports(:tennis), payer: sarah, hours: 10,
                                         price_cents: 95_500, expiry_weeks: 52, payout: "per_lesson")
      Buy.grant(purchase, charged_cents: 0, now: Time.current)

      remove

      assert_equal 0, purchase.credit_batch.reload.left_minutes
      assert_empty CardRefund.all
      assert_equal "Daniel is no longer on HiCoach, so your 10 h of tennis credit with Daniel can't be used.",
                   Push::Words.new(told(sarah).sole).message.body
    end

    test "only staff named to approve payouts remove a coach, with a reason, and never themselves" do
      buy
      travel_to now
      remove_as = ->(by, reason = "Gone") { assert_raises(Admin::Refused) { Admin::CoachRemovals.remove(daniel, reason: reason, by: by, now: now) }.message }
      StaffMember.create!(email: "lisa@hicoach.app", user: lisa)

      assert_equal "Only staff named to approve payouts can remove a coach.", remove_as.(lisa)
      assert_equal "Write why Daniel Reyes is removed.", remove_as.(nina, " ")
      StaffMember.create!(email: "daniel@hicoach.app", user: daniel.user, approves_payouts: true)
      assert_equal "You can't remove your own account.", remove_as.(daniel.user)
      assert_nil daniel.reload.removed_at
      assert_not Identity::Access.refused?(daniel.user.reload)
      assert_empty CardRefund.all
    end

    test "a coach whose account was already switched off can be removed, and one switched on again is a coach again" do
      first = buy
      travel_to now
      Admin::AccountSwitches.off(daniel.user, reason: "Looking into a complaint", by: nina, now: Time.current)
      assert_empty CardRefund.all, "switching off alone pays nothing back"
      LapseRequestsJob.perform_now
      assert_equal 600, first.credit_batch.reload.left_minutes

      remove
      assert_equal [ 91_512 ], refunds(first).pluck(:amount_cents)
      assert_equal %w[removed switched_off], AccountSwitch.where(user: daniel.user).pluck(:action).sort

      Admin::AccountSwitches.on(daniel.user.reload, by: nina, now: Time.current)
      assert_nil daniel.reload.removed_at
      later = buy(lisa, at: "2026-12-13 10:00")
      LapseRequestsJob.perform_now
      assert_equal 600, later.credit_batch.reload.left_minutes
      assert_empty refunds(later)
    end

    test "a package the bank approves after the coach was removed is not taken" do
      travel_to now
      package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
      run = Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: Time.current)
      intent_id = run.start[:intent_id]
      remove
      @fake.approve(intent_id)

      assert_raises(Requests::Refused) { run.finish(intent_id) }
      assert_equal [ "failed", [], [ intent_id ] ], [ PackagePurchase.find_by!(intent_id: intent_id).status, @fake.captured, @fake.released ]
      assert_empty CreditBatch.where(payer: sarah)
    end
  end
end
