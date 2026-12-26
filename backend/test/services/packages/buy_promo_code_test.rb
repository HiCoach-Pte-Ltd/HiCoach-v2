require "test_helper"

# A coach's promo code on a package purchase (spec, "Promo codes", "A coach's code on a package"; slice 11,
# piece 15). Sat 12 Dec 2026, 8:45 am. Daniel offers 10 hours of tennis for S$955 and has the code SUMMER,
# S$40 off, for lessons and packages. Sarah Koh buys with her saved card.
module Packages
  class BuyPromoCodeTest < ActiveJob::TestCase
    def now = t("2026-12-12 08:45")
    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)
    def lisa = users(:lisa)

    setup do
      travel_to now
      CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
      @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
      @link = PackageLink.create!(coach_profile: daniel, package: @package)
      @code = code("SUMMER", amount_off_cents: 4000)
      give_card(sarah)
    end

    def code(word, coach: daniel, packages: true, **more)
      PromoCode.create!({ code: word, coach_profile: coach, packages: packages, weekly_weeks: 1 }.merge(more))
    end

    def buy(typed, link: @link, user: sarah, **more) = Buy.new(link.reload, user, now: Time.current, promo_code: typed, **more)
    def link_for(package = @package) = PackageLink.create!(coach_profile: daniel, package: package)
    def uses(promo = @code) = promo.uses.counted.count
    def credit(user = sarah) = CreditBatch.where(payer: user, coach_profile: daniel)
    def earnings(purchase) = CoachEarning.where(package_purchase: purchase).pluck(:source, :amount_cents)
    def notice = Push::Words.for(Notification.where(user: daniel.user, kind: "package_bought").sole).body

    # Why a code is refused, as the student reads it; nothing is bought and nothing asked of the card.
    def refusal(typed, fake, **more)
      error = assert_raises(Requests::Refused) { buy(typed, **more).call }
      assert_equal "promo_code", error.code
      assert_empty fake.held
      assert_empty fake.captured
      error.message
    end

    test "an amount off: the card pays the price less the code, the fee is worked out on that, and the coach bears it" do
      with_payments do |fake|
        purchase = buy(" summer ").call

        # Held for the price after the code, and taken for it.
        assert_equal 91_500, fake.intent(purchase.intent_id).amount_cents
        assert_equal [ [ purchase.intent_id, 91_500 ] ], fake.captured
        assert_equal [ "paid", 95_500, 4000, 91_500, @code ],
                     [ purchase.status, purchase.price_cents, purchase.promo_off_cents, purchase.charged_cents, purchase.promo_code ]
        # 3.6% of S$915 is S$32.94, plus S$0.50 and S$0.50 for each of the 10 hours: S$38.44.
        assert_equal [ 87_656, 8765 ], [ purchase.coach_cents, purchase.hour_cents ]
        assert_equal 600, credit.sole.minutes
        assert_equal 1, uses
        assert_equal "Sarah bought 10 hours of tennis for S$915. Sarah used your code SUMMER: S$40 off.", notice
        assert_equal "Bought Sat 12 Dec for S$915. Sarah used your code SUMMER: S$40 off.",
                     Coach::PackageLinks.new(daniel, now: Time.current).call.sole[:line]
      end
    end

    test "a percentage drops its part of a cent, and Paid upfront puts the discounted price less its fee in the wallet" do
      package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 2, price_cents: 8550, payout: "upfront")
      third = code("THIRD", percent_off: 33)
      with_payments do |fake|
        purchase = buy("THIRD", link: link_for(package)).call

        # 33% of S$85.50 is S$28.215: S$28.21 comes off, not S$28.22.
        assert_equal [ 2821, 5729 ], [ purchase.promo_off_cents, purchase.charged_cents ]
        assert_equal [ [ purchase.intent_id, 5729 ] ], fake.captured
        # 3.6% of S$57.29 rounded up is S$2.07, plus S$0.50 and S$1 for the 2 hours: S$3.57.
        assert_equal [ [ "package_upfront", 5372 ] ], earnings(purchase)
        assert_equal 1, uses(third)
      end
    end

    test "a code comes off a package the coach already priced as a discount, as its price stands" do
      @package.update!(discount_percent: 15, price_cents: 68_000)
      code("TENOFF", percent_off: 10)
      with_payments do |fake|
        purchase = buy("tenoff").call
        assert_equal [ 68_000, 6800, 61_200 ], [ purchase.price_cents, purchase.promo_off_cents, purchase.charged_cents ]
        assert_equal [ [ purchase.intent_id, 61_200 ] ], fake.captured
      end
    end

    test "no code typed buys at the package's price, and the purchase has no code" do
      with_payments do |fake|
        purchase = buy(nil).call
        assert_equal [ 95_500, 0, nil, 95_500 ], [ purchase.charged_cents, purchase.promo_off_cents, purchase.promo_code, fake.captured.sole.last ]
        assert_equal 0, uses
      end
    end

    # Open money point 2: exactly S$0.
    %w[per_lesson upfront].each do |payout|
      test "a 100% code gives a #{payout} package with no payment, no fee and nothing for the coach" do
        @package.update!(payout: payout)
        free = code("FREE100", percent_off: 100)
        with_payments do |fake|
          # Airwallex can't be reached: a purchase that asked it anything would be refused.
          fake.down = true
          purchase = buy("free100").call
          fake.down = false

          assert_equal [ "paid", 95_500, 95_500, 0, nil ],
                       [ purchase.status, purchase.price_cents, purchase.promo_off_cents, purchase.charged_cents, purchase.intent_id ]
          assert_equal [ 0, 0 ], [ purchase.fee.package_fee_cents(purchase.charged_cents, purchase.hours), purchase.coach_cents ]
          assert purchase.settled?
          assert_empty earnings(purchase)
          assert_equal [ 600, Date.new(2027, 12, 11) ], [ credit.sole.minutes, credit.sole.expires_on ]
          assert_equal 1, uses(free)
          assert_equal "Sarah bought 10 hours of tennis for S$0. Sarah used your code FREE100: S$955 off.", notice

          # A lesson paid with that credit brings the coach nothing either, and nothing is asked of the card.
          lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-14 09:00"), ends_at: t("2026-12-14 10:00"))
          travel_to lesson.ends_at
          lesson.update!(status: "completed")
          assert_equal 60, lesson.reload.reserved_credit_minutes
          assert_empty earnings(purchase)
          assert_empty fake.held
          assert_empty fake.captured
        end
      end
    end

    test "an amount off takes no more than the price, so a larger amount makes the package free" do
      package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 2, price_cents: 3000)
      with_payments do |fake|
        purchase = buy("SUMMER", link: link_for(package)).call
        assert_equal [ "paid", 3000, 0 ], [ purchase.status, purchase.promo_off_cents, purchase.charged_cents ]
        assert_empty fake.captured
      end
    end

    # Open money point 1: above S$0 but under the lowest price a package of those hours can have (S$5.71 for 10).
    test "a code that would leave a price under the lowest a package can have is refused, and nothing is bought" do
      package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 5000)
      ninety = code("NINETY", percent_off: 90)
      with_payments do |fake|
        # S$5 would be left, and the fee on S$5 is S$5.68.
        assert_equal "NINETY would bring this package under S$5.71, the lowest price a 10-hour package can have, so it can't be used here.",
                     refusal("NINETY", fake, link: link_for(package))
        assert_empty PackagePurchase.where(package: package)
        assert_empty credit
        assert_equal 0, uses(ninety)

        # A cent under the lowest price is refused too: 90% off S$57 leaves S$5.70.
        package.update!(price_cents: 5700)
        assert_match "under S$5.71", refusal("NINETY", fake, link: link_for(package))

        # Exactly the lowest price is allowed: 90% off S$57.10 leaves S$5.71, which is all fee.
        package.update!(price_cents: 5710)
        purchase = buy("NINETY", link: link_for(package)).call
        assert_equal [ 571, 0 ], [ purchase.charged_cents, purchase.coach_cents ]
      end
    end

    test "a code that can't be used on a package says why, and nothing is bought" do
      code("LESSONS", packages: false, percent_off: 10)
      hicoach = PromoCode.create!(code: "HICOACH", percent_off: 10)
      code("ENDED", percent_off: 10, ends_on: Date.new(2026, 12, 11))
      code("WELCOME", percent_off: 10, new_students_only: true)
      code("MEIS", coach: coach_profiles(:mei), percent_off: 10)
      with_payments do |fake|
        assert_equal "LESSONS is for lessons, not packages.", refusal("lessons", fake)
        assert_equal "HICOACH is for lessons, not packages.", refusal("HICOACH", fake)
        # Whatever its row says, a HiCoach code never comes off a package: the coach would bear it.
        hicoach.update_columns(packages: true)
        assert_equal "HICOACH is for lessons, not packages.", refusal("HICOACH", fake)
        assert_equal "ENDED has ended.", refusal("ENDED", fake)
        assert_equal "NOPE isn't a code we know. Check the spelling.", refusal("nope", fake)
        assert_equal "MEIS isn't a code we know. Check the spelling.", refusal("MEIS", fake)
        assert_equal "That isn't a code we know. Check the spelling.", refusal("no", fake)

        CoachStudent.create!(coach_profile: daniel, payer: sarah, learner: learners(:sarah_koh), joined_on: Date.new(2026, 9, 1))
        assert_equal "WELCOME is for students new to this coach.", refusal("WELCOME", fake)
        assert_empty PackagePurchase.where(package_link: @link)
      end
    end

    test "a login uses a code once, and a code is used no more often than its total limit" do
      @code.update!(max_uses: 2)
      give_card(lisa)
      with_payments do |fake|
        buy("SUMMER").call
        travel 11.minutes
        assert_equal "You've already used SUMMER.", refusal("SUMMER", fake.tap { _1.captured.clear }, link: link_for, **yes_another(@package, sarah))

        buy("SUMMER", link: link_for, user: lisa).call
        marcus = users(:marcus)
        give_card(marcus)
        assert_equal "SUMMER has been used as many times as it allows.", refusal("SUMMER", fake.tap { _1.captured.clear }, link: link_for, user: marcus)
        assert_equal 2, uses
      end
    end

    test "a code the login used on a lesson can't be used on a package" do
      alex = users(:alex)
      give_card(alex)
      PromoCodes::Uses.count!(@code, payer: alex, on: lessons(:alex_sun))
      with_payments do |fake|
        assert_equal "You've already used SUMMER.", refusal("SUMMER", fake, user: alex)
        assert_empty credit(alex)
        assert_equal 1, uses
      end
    end

    # Open money point 4: when a use counts.
    test "a declined card gives the use back, so the same login can pay again with the code" do
      with_payments do |fake|
        fake.decline_with = "card_declined"
        assert_equal "package_card_declined", assert_raises(Requests::Refused) { buy("SUMMER").call }.code
        assert_equal [ 0, 1 ], [ uses, @code.uses.where.not(given_back_at: nil).count ]

        fake.decline_with = nil
        purchase = buy("SUMMER").call
        assert_equal [ 91_500, 1 ], [ purchase.charged_cents, uses ]
      end
    end

    test "when Airwallex can't be reached to open the payment, the use comes back at once" do
      with_payments do |fake|
        fake.down = true
        assert_equal "card_hold_unavailable", assert_raises(Requests::Refused) { buy("SUMMER").call }.code
        assert_raises(Payments::Unavailable) { buy("SUMMER").start }
        # No payment was opened, so nothing would ever look at these tries again.
        assert_equal [ 0, [ "failed" ] ], [ uses, PackagePurchase.where(payer: sarah).distinct.pluck(:status) ]

        # Sarah can use the code somewhere else: on another link of Daniel's.
        fake.down = false
        assert_equal [ 91_500, 1 ], [ buy("SUMMER", link: link_for).call.charged_cents, uses ]
      end
    end

    test "when the bank wants to approve it the use stays the student's, and the bank's form asks for the price they pressed" do
      @code.update!(max_uses: 1)
      give_card(lisa)
      with_payments do |fake|
        fake.needs_action = true
        assert_equal "package_needs_approval", assert_raises(Requests::Refused) { buy("SUMMER").call }.code
        # The last use is still Sarah's between pressing Pay and opening the bank's form, so nobody takes it
        # from under the price she pressed.
        assert_equal 1, uses
        assert_equal "SUMMER has been used as many times as it allows.", refusal("SUMMER", fake, link: link_for, user: lisa)
        # Nor does the coach stopping the code change it (choice 8: once counted, the price stands). The page
        # that asks for the bank's approval says the price she pressed.
        @code.update!(stopped_at: Time.current)
        page = PackageLinks::Page.new(@link.reload, sarah, now: Time.current, promo_code: "SUMMER")
        assert_equal [ "SUMMER", nil ], [ page.promo_code, page.promo_refusal ]
        assert_includes page.approve_line, "S$915 (S$40 off with SUMMER) is taken from your card once you have."

        setup = buy("SUMMER").start
        assert_equal [ 91_500, 1 ], [ fake.intent(setup[:intent_id]).amount_cents, uses ]
        assert_equal PackagePurchase.find_by!(intent_id: setup[:intent_id]), @code.uses.counted.sole.package_purchase
        # While her payment is open too.
        @code.update!(stopped_at: nil)
        fake.needs_action = false
        assert_equal "SUMMER has been used as many times as it allows.", refusal("SUMMER", fake, link: link_for, user: lisa)

        # Opening the form again replaces her try: still one use, on the new try, at the price she pressed,
        # the code stopped or not.
        @code.update!(stopped_at: Time.current)
        again = buy("SUMMER").start
        assert_equal [ 91_500, 1 ], [ fake.intent(again[:intent_id]).amount_cents, uses ]
        assert_equal PackagePurchase.find_by!(intent_id: again[:intent_id]), @code.uses.counted.sole.package_purchase
        fake.approve(again[:intent_id])
        purchase = buy("SUMMER").finish(again[:intent_id])
        assert_equal [ "paid", 91_500, 1 ], [ purchase.status, purchase.charged_cents, uses ]
        assert_equal [ [ again[:intent_id], 91_500 ] ], fake.captured
      end
    end

    test "a use kept for the bank's approval comes back when the student goes on without the code, or never comes back" do
      give_card(lisa)
      with_payments do |fake|
        fake.needs_action = true
        assert_equal "package_needs_approval", assert_raises(Requests::Refused) { buy("SUMMER").call }.code
        assert_equal 1, uses
        # She opens the bank's form with no code: the full price, and the use is hers to spend elsewhere.
        setup = buy(nil).start
        assert_equal [ 95_500, 0 ], [ fake.intent(setup[:intent_id]).amount_cents, uses ]

        # Lisa presses Pay with the code, is asked to approve, and walks away.
        assert_equal "package_needs_approval", assert_raises(Requests::Refused) { buy("SUMMER", link: link_for, user: lisa).call }.code
        assert_equal 1, uses
        Buy.sweep(now: Time.current + 1.day)
        assert_equal 1, uses
        Buy.sweep(now: Time.current + 2.days + 1.hour)
        assert_equal 0, uses
      end
    end

    test "another code typed while the bank is waited for is the one that comes off, not the code kept" do
      ten = code("TENPC", percent_off: 10)
      with_payments do |fake|
        fake.needs_action = true
        assert_raises(Requests::Refused) { buy("SUMMER").call }
        setup = buy("TENPC").start
        # 10% of S$955 is S$95.50, so S$859.50; SUMMER would make it S$915.
        assert_equal [ 85_950, 0, 1 ], [ fake.intent(setup[:intent_id]).amount_cents, uses, uses(ten) ]
      end
    end

    test "a kept code never comes off a price the student didn't press: the package's price changed while the bank was waited for" do
      ten = code("TENPC", percent_off: 10)
      with_payments do |fake|
        fake.needs_action = true
        assert_equal "package_needs_approval", assert_raises(Requests::Refused) { buy("TENPC").call }.code
        assert_equal [ 9550, 1 ], [ PackagePurchase.where(payer: sarah).sole.promo_off_cents, uses(ten) ]
        # Daniel stops the code and raises the price to S$2,000. 10% of that is S$200, which she never saw.
        ten.update!(stopped_at: Time.current)
        @package.update!(price_cents: 200_000)
        said = "The package's price changed, so TENPC can't be used now."
        page = PackageLinks::Page.new(@link.reload, sarah, now: Time.current, promo_code: "TENPC")
        assert_equal [ nil, said ], [ page.promo_code, page.promo_refusal ]
        assert_includes page.approve_line, "S$2,000 is taken from your card once you have."
        error = assert_raises(Requests::Refused) { buy("TENPC").start }
        assert_equal [ "promo_code", said, 1 ], [ error.code, error.message, uses(ten) ]

        # She goes on without it: the new price, and the use comes back.
        setup = buy(nil).start
        assert_equal [ 200_000, 0 ], [ fake.intent(setup[:intent_id]).amount_cents, uses(ten) ]
      end
    end

    # What happens between a new try reading the kept use and moving it to itself.
    def while_taking_over(meanwhile)
      original = PromoCodes::Uses.method(:count_on_purchase!)
      PromoCodes::Uses.define_singleton_method(:count_on_purchase!) do |code, **more|
        meanwhile.call
        original.call(code, **more)
      end
      yield
    ensure
      PromoCodes::Uses.define_singleton_method(:count_on_purchase!, original)
    end

    test "a use the clean-up gives back while a new try is taking it over is counted afresh, never lost" do
      @code.update!(max_uses: 1)
      with_payments do |fake|
        fake.needs_action = true
        assert_equal "package_needs_approval", assert_raises(Requests::Refused) { buy("SUMMER").call }.code
        kept = @code.uses.counted.sole
        clean_up = -> { PromoCodeUse.counted.update_all(given_back_at: Time.current) }

        # Someone else took the last use in between: no discount without a use.
        taken = -> { clean_up.call && PromoCodeUse.create!(promo_code: @code, user: lisa) }
        error = while_taking_over(taken) { assert_raises(Requests::Refused) { buy("SUMMER").start } }
        assert_equal [ "promo_code", "SUMMER has been used as many times as it allows." ], [ error.code, error.message ]
        assert_empty PackagePurchase.where(payer: sarah, status: "starting")

        # Nobody did: the new try counts its own use, at the price she pressed.
        kept.update!(given_back_at: nil)
        setup = while_taking_over(clean_up) { buy("SUMMER").start }
        fresh = @code.uses.counted.sole
        assert_equal 91_500, fake.intent(setup[:intent_id]).amount_cents
        assert_equal [ PackagePurchase.find_by!(intent_id: setup[:intent_id]), true ], [ fresh.package_purchase, kept.reload.given_back_at.present? ]
      end
    end

    test "a code kept for the bank's approval says so when the student tries it somewhere else" do
      with_payments do |fake|
        fake.needs_action = true
        assert_equal "package_needs_approval", assert_raises(Requests::Refused) { buy("SUMMER").call }.code
        held = "SUMMER is held for a package payment that's waiting for your bank. To use it here, go on with that package without the code."
        # Another link of Daniel's, and a lesson with him.
        assert_equal held, refusal("SUMMER", fake, link: link_for)
        lesson = assert_raises(PromoCodes::Refused) do
          PromoCodes::Find.call(typed: "SUMMER", coach: daniel, sport: sports(:tennis), payer: sarah, starts_at: t("2026-12-14 10:00"))
        end
        assert_equal held, lesson.message

        # Once she has paid with it, it is used.
        fake.needs_action = false
        assert_equal "paid", buy("SUMMER").call.status
        travel 11.minutes
        assert_equal "You've already used SUMMER.", assert_raises(Requests::Refused) { buy("SUMMER", link: link_for, **yes_another(@package, sarah)).call }.message
      end
    end

    test "a kept use is the student's for 2 days from when it was first counted, however often they press the button" do
      with_payments do |fake|
        fake.needs_action = true
        assert_equal "package_needs_approval", assert_raises(Requests::Refused) { buy("SUMMER").call }.code
        @code.update!(stopped_at: Time.current)
        # A day and 23 hours on she presses again and the bank asks again: still hers, on the new try.
        travel_to now + 1.day + 23.hours
        assert_equal "package_needs_approval", assert_raises(Requests::Refused) { buy("SUMMER").call }.code
        assert_equal 1, uses

        # The 2 days run from the first press, not from the newest.
        travel_to now + 2.days + 1.hour
        Buy.sweep(now: Time.current)
        assert_equal 0, uses
        assert_equal "SUMMER has ended.", refusal("SUMMER", fake)
      end
    end

    test "after those 2 days a new try doesn't take the use over, with the bank's form open or not" do
      with_payments do |fake|
        fake.needs_action = true
        assert_equal "package_needs_approval", assert_raises(Requests::Refused) { buy("SUMMER").call }.code
        @code.update!(stopped_at: Time.current)
        travel_to now + 1.day + 23.hours
        open = buy("SUMMER").start
        assert_equal [ 91_500, 1 ], [ fake.intent(open[:intent_id]).amount_cents, uses ]

        # She opens the form again after the 2 days: the stopped code is refused, as for anyone.
        travel_to now + 2.days + 1.hour
        error = assert_raises(Requests::Refused) { buy("SUMMER").start }
        assert_equal [ "promo_code", "SUMMER has ended." ], [ error.code, error.message ]
        page = PackageLinks::Page.new(@link.reload, sarah, now: Time.current, promo_code: "SUMMER")
        assert_equal [ nil, "SUMMER has ended." ], [ page.promo_code, page.promo_refusal ]
        Buy.sweep(now: Time.current)
        assert_equal 0, uses
        setup = buy(nil).start
        assert_equal 95_500, fake.intent(setup[:intent_id]).amount_cents
      end
    end

    test "after those 2 days the code can be used again at once, before the hourly job has given it back" do
      with_payments do |fake|
        @code.update!(max_uses: 1)
        fake.needs_action = true
        assert_equal "package_needs_approval", assert_raises(Requests::Refused) { buy("SUMMER").call }.code
        fake.needs_action = false
        taken = -> { assert_raises(PromoCodes::Refused) { PromoCodes::Find.call(typed: "SUMMER", coach: daniel, sport: sports(:tennis), payer: users(:lisa), package: true) }.message }
        travel_to now + 2.days - 1.minute
        assert_equal "SUMMER has been used as many times as it allows.", taken.call

        travel_to now + 2.days
        page = PackageLinks::Page.new(@link.reload, sarah, now: Time.current, promo_code: "SUMMER")
        assert_equal [ "SUMMER", nil ], [ page.promo_code&.then { _1.try(:code) || _1 }, page.promo_refusal ]
        bought = buy("SUMMER").call
        assert_equal [ "paid", 91_500, 1 ], [ bought.status, bought.charged_cents, uses ]
        assert_equal bought, @code.uses.counted.sole.package_purchase
        assert_equal "SUMMER has been used as many times as it allows.", taken.call
      end
    end

    test "a payment left unfinished gives the use back when it is given up after 2 days, and one the bank cancels at once" do
      with_payments do |fake|
        left = buy("SUMMER").start
        travel_to now + 2.days + 1.hour
        Buy.sweep(now: Time.current)
        assert_equal [ "failed", 0 ], [ PackagePurchase.find_by(intent_id: left[:intent_id]).status, uses ]

        cancelled = buy("SUMMER").start
        assert_equal 1, uses
        fake.intent_becomes(cancelled[:intent_id], "CANCELLED")
        Buy.settle(PackagePurchase.find_by(intent_id: cancelled[:intent_id]), now: Time.current)
        assert_equal 0, uses
      end
    end

    test "a try that stopped before its payment was opened is given up after 2 days, and its use comes back" do
      with_payments do |fake|
        fake.define_singleton_method(:create_payment) { |**| raise "the server fell over" }
        assert_raises(RuntimeError) { buy("SUMMER").call }
        stopped = PackagePurchase.find_by!(payer: sarah)
        assert_equal [ "starting", nil, 1 ], [ stopped.status, stopped.intent_id, uses ]

        Buy.sweep(now: Time.current + 1.day)
        assert_equal [ "starting", 1 ], [ stopped.reload.status, uses ]
        Buy.sweep(now: Time.current + 2.days + 1.hour)
        assert_equal [ "failed", 0 ], [ stopped.reload.status, uses ]
      end
    end

    test "a link that closes while the student is paying takes nothing and gives the use back" do
      with_payments do |fake|
        setup = buy("SUMMER").start
        @package.update!(status: "paused")
        fake.approve(setup[:intent_id])
        assert_equal "package_link_closed", assert_raises(Requests::Refused) { buy("SUMMER").finish(setup[:intent_id]) }.code
        assert_empty fake.captured
        assert_equal 0, uses
      end
    end

    test "on a site with payments off the code is still read, kept on the purchase and counted" do
      purchase = buy("SUMMER").call
      assert_equal [ "paid", 4000, 0, 1 ], [ purchase.status, purchase.promo_off_cents, purchase.charged_cents, uses ]
      assert_equal "promo_code", assert_raises(Requests::Refused) { buy("SUMMER", link: link_for).call }.code
    end

    # Open money point 3: the code comes off this purchase only.
    test "a package bought with a code renews by itself at the package's own price" do
      with_payments do |fake|
        first = buy("SUMMER").call
        assert first.auto_renew
        fake.captured.clear

        perform_enqueued_jobs(only: RenewPackageJob) do
          create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-14 09:00"), ends_at: t("2026-12-14 19:00"))
        end

        renewal = first.reload.renewal
        assert_equal [ "paid", 95_500, 0, nil, 95_500 ],
                     [ renewal.status, renewal.price_cents, renewal.promo_off_cents, renewal.promo_code, renewal.charged_cents ]
        assert_equal [ [ renewal.intent_id, 95_500 ] ], fake.captured
        assert_equal 1, uses
        assert_empty Notification.where(user: sarah, kind: "package_renewal_stopped")
      end
    end

    # Open money point 5: what a removed coach pays back follows what was charged.
    test "a removed coach pays back unused credit at the discounted purchase's value, and nothing for a free one" do
      StaffMember.create!(email: "nina@hicoach.app", user: users(:nina), approves_payouts: true)
      code("FREE100", percent_off: 100)
      give_card(lisa)
      with_payments do |fake|
        paid = buy("SUMMER").call
        free = buy("FREE100", link: link_for, user: lisa).call
        # Sarah has used 3 of her 10 hours: 3 x S$87.65 has reached Daniel.
        lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-13 09:00"), ends_at: t("2026-12-13 12:00"))
        travel_to lesson.ends_at
        lesson.update!(status: "completed")
        assert_equal 26_295, paid.reload.paid_out_cents

        Admin::CoachRemovals.remove(daniel, reason: "Stopped answering students", by: users(:nina), now: Time.current)
        perform_enqueued_jobs(only: CardRefundsJob)

        # The 7 unused hours: S$876.56 less the S$262.95 Daniel was paid. HiCoach's fee on the S$915 is not returned.
        assert_equal [ 61_361 ], CardRefund.where(package_purchase: paid).pluck(:amount_cents)
        assert_equal [ [ paid.intent_id, 61_361 ] ], fake.refunds.values.map { _1.values_at(:intent_id, :amount_cents) }
        assert_equal [ 61_361, 420 ], [ paid.reload.paid_back_cents, paid.credit_batch.paid_back_minutes ]
        # Nothing was paid for the free one, so nothing goes back; its credit ends all the same.
        assert_empty CardRefund.where(package_purchase: free)
        assert_equal [ 0, 600 ], [ free.reload.paid_back_cents, free.credit_batch.paid_back_minutes ]
      end
    end

    # Rule 12: after a chargeback the coach pays back only what the student was charged (Packages::Chargeback,
    # unchanged by this piece: it works from what the purchase says the card paid).
    test "a bank that takes back a package bought with a code takes the discounted purchase's value off the wallet" do
      package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: "upfront")
      with_payments do |fake|
        purchase = buy("SUMMER", link: link_for(package)).call
        assert_equal [ [ "package_upfront", 87_656 ] ], earnings(purchase)

        fake.dispute_becomes("dst_1", intent_id: purchase.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 91_500)
        dispute = Payments::Chargeback.new("dst_1", now: Time.current).call

        # All 10 hours are unused: what Daniel received for the S$915, not what S$955 would have brought him.
        assert_equal [ purchase, 600, 87_656 ], [ dispute.package_purchase, dispute.credit_minutes, dispute.credit_cents ]
        assert_equal [ [ "package_upfront", 87_656 ], [ "chargeback", -87_656 ] ], earnings(purchase).sort.reverse
        assert_equal 0, purchase.credit_batch.reload.left_minutes
        assert_not UnpaidCharge.owing_by?(sarah)
      end
    end
  end
end
