require "test_helper"

# A package bought by hand whose price Airwallex holds and won't take (spec, "A package payment is taken once", 6):
# tried for a day, then let go. Nina has never had anything from Daniel, and buys 2 hours of tennis for S$190.
module Packages
  class HeldByHandTest < ActiveJob::TestCase
    def daniel = coach_profiles(:daniel)
    def nina = users(:nina)
    def told = Notification.where(user: nina, kind: "package_not_bought")
    def tries = PackagePurchase.where(payer: nina).order(:created_at)
    def buy(service = Buy, **more) = service.new(@link, nina, now: Time.current, auto_renew: true, **more)
    def refused(&) = assert_raises(Requests::Refused, &).code
    def on_home = Student::Home.new(nina, now: Time.current)

    setup do
      travel_to t("2026-12-12 08:45")
      @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 2, price_cents: 19_000, expiry_weeks: 4)
      @link = PackageLink.create!(coach_profile: daniel, package: @package)
      give_card(nina)
    end

    def hourly(times = 1)
      times.times do
        travel 1.hour
        PackageCreditsJob.perform_now
        CardRefundsJob.perform_now
      end
    end

    def staff_heard(&) = capture_error_reports(Payments::Unavailable, &).map { _1.context[:package_purchase] }

    # From now on Airwallex holds money and doesn't take it. Returns what puts that right.
    def wont_take(fake)
      fake.define_singleton_method(:capture) { |*| raise Payments::Unavailable.new("not now", code: "provider_error", status: 400) }
      -> { fake.singleton_class.remove_method(:capture) }
    end

    # The try pressed at 8:45 am, its price held and not taken.
    def held(fake)
      wont_take(fake).tap do
        assert_equal "card_hold_unavailable", refused { buy.call }
        assert_equal [ [ tries.sole.intent_id, 19_000 ] ], fake.held
      end
    end

    # Airwallex took S$190 once, for this purchase, nothing is held or going back, and there is one lot of credit.
    def assert_paid_once(fake, purchase)
      hourly(3)
      assert_equal [ [ purchase.intent_id, 19_000 ] ], fake.captured
      assert_equal [ [], {} ], [ fake.held, fake.refunds ]
      assert_equal [ [ purchase.id, 120 ] ], CreditBatch.where(payer: nina).pluck(:package_purchase_id, :minutes)
    end

    test "a hold Airwallex won't take is let go after a day, the student and staff are told once, and it can be bought again" do
      with_payments do |fake|
        mended = held(fake)
        assert_empty(staff_heard { hourly(24) })
        assert_equal [ "starting", 1, 0 ], [ tries.sole.status, fake.held.size, told.count ]

        assert_equal([ tries.sole.id ], staff_heard { hourly(5) })
        assert_equal [ "failed", "not_finished", [] ], [ *tries.sole.values_at(:status, :failure_code), fake.held ]
        assert_equal [ "The payment for your 2 hours of tennis with Daniel didn't go through, and nothing was charged. You can buy it again." ],
                     told.map { Push::Words.for(_1).body }
        assert_equal @link.url, told.sole.data["link_url"]
        mended.call
        assert_paid_once(fake, buy.call)
      end
    end

    test "the bank's form approved and never taken ends the same way" do
      with_payments do |fake|
        intent_id = buy.start[:intent_id]
        wont_take(fake)
        fake.approve(intent_id)
        assert_raises(Payments::Unavailable) { buy.finish(intent_id) }
        assert_equal([ tries.sole.id ], staff_heard { hourly(26) })
        assert_equal [ "failed", [], 1 ], [ tries.sole.status, fake.held, told.count ]
        assert_equal "payment_not_approved", refused { buy.finish(intent_id) }
      end
    end

    test "Home says it to someone who has nothing else with that coach, until the package is bought" do
      with_payments do |fake|
        assert_not_includes on_home.coaches.map(&:name), "Daniel Reyes"
        mended = held(fake)
        hourly(25)
        card = on_home.coaches.find { _1.name == "Daniel Reyes" }
        assert_equal [ Push::Words.for(told.sole).body, "Buy it again", "/p/#{@link.display_code}" ], card.not_renewed.sole.to_h.values_at(:line, :button, :path)
        mended.call
        travel 1.minute
        buy.call
        assert_empty on_home.coaches.find { _1.name == "Daniel Reyes" }.not_renewed
      end
    end

    test "Home doesn't say it of a coach whose account is switched off: their packages can't be bought" do
      with_payments do |fake|
        held(fake)
        hourly(25)
        assert_equal 1, told.count
        daniel.user.update_columns(switched_off_at: Time.current)
        assert_not_includes on_home.coaches.map(&:name), "Daniel Reyes"
      end
    end

    test "Airwallex takes it on the first try after a day: the credit is given, and nothing is let go" do
      with_payments do |fake|
        mended = held(fake)
        hourly(24)
        mended.call
        assert_empty(staff_heard { assert_paid_once(fake, tries.sole) })
        assert_empty told
      end
    end

    # Its answer was lost, so the hold looks untaken: letting go is refused, and Airwallex's word an hour later counts.
    test "the money was taken after all when the hold is about to be let go: the credit is given" do
      with_payments do |fake|
        held(fake)
        hourly(24)
        fake.singleton_class.remove_method(:capture)
        take = fake.method(:capture)
        fake.define_singleton_method(:capture) do |id, cents|
          take.call(id, cents)
          raise Payments::Unavailable, "timed out"
        end
        assert_empty(staff_heard { assert_paid_once(fake, tries.sole) })
        assert_equal [ "paid", 0 ], [ tries.sole.status, told.count ]
      end
    end

    test "Airwallex can't be asked after a day: staff hear every hour, nothing is let go and the student isn't told" do
      with_payments do |fake|
        held(fake)
        hourly(24)
        fake.down = true
        assert_equal([ tries.sole.id ] * 3, staff_heard { hourly(3) })
        assert_equal [ "starting", 0 ], [ tries.sole.status, told.count ]
        assert_equal "card_hold_unavailable", refused { buy.call }
        fake.down = false
        assert_equal([ tries.sole.id ], staff_heard { hourly(2) })
        assert_equal [ "failed", [], 1 ], [ tries.sole.status, fake.held, told.count ]
      end
    end

    test "Airwallex lets go and its answer is lost: they are told once it says so" do
      with_payments do |fake|
        held(fake)
        hourly(24)
        let_go = fake.method(:release)
        fake.define_singleton_method(:release) do |id|
          let_go.call(id)
          raise Payments::Unavailable, "timed out"
        end
        hourly
        assert_equal [ "starting", 0 ], [ tries.sole.status, told.count ]
        Buy.settle(tries.sole, now: Time.current) # Airwallex's own message comes first
        assert_equal([ tries.sole.id ], staff_heard { hourly(3) })
        assert_equal [ "failed", 1 ], [ tries.sole.status, told.count ]
      end
    end

    { "the bank's form" => Buy, "a PayNow code" => PayNow }.each do |what, service|
      test "#{what} nobody has finished keeps its 2 days, and nobody is told of it" do
        with_paynow do
          buy(service).start
          assert_empty(staff_heard { hourly(47) })
          assert_equal "starting", tries.sole.status
          assert_empty(staff_heard { hourly(3) })
          assert_equal [ %w[failed abandoned], 0 ], [ tries.sole.values_at(:status, :failure_code), told.count ]
        end
      end
    end

    test "a hold that was stuck before this was built, 3 days old, is let go in the next hour" do
      with_payments do |fake|
        held(fake)
        travel 3.days
        assert_equal([ tries.sole.id ], staff_heard { hourly })
        assert_equal [ "failed", [], 1 ], [ tries.sole.status, fake.held, told.count ]
      end
    end

    test "a promo code used on it can be used again" do
      code = PromoCode.create!(code: "ONCE", coach_profile: daniel, percent_off: 10, packages: true, max_uses: 1)
      with_payments do |fake|
        mended = wont_take(fake)
        assert_equal "card_hold_unavailable", refused { buy(promo_code: "ONCE").call }
        hourly(25)
        assert_empty PromoCodeUse.counted.where(promo_code: code)
        mended.call
        assert_equal 17_100, buy(promo_code: "ONCE").call.charged_cents
      end
    end

    test "the package is off sale when the hold is let go: nothing says it can be bought again" do
      with_payments do |fake|
        held(fake)
        hourly(24)
        # Paused after Airwallex was asked, before the student is told.
        let_go = fake.method(:release)
        package = @package
        fake.define_singleton_method(:release) { |id| let_go.call(id).tap { package.update!(status: "paused") } }
        hourly
        assert_equal [ nil, "/my/home" ], [ told.sole.data["link_url"], Push::Words.for(told.sole).address ]
      end
    end

    test "the account is switched off as the hold is let go: they are told nothing" do
      with_payments do |fake|
        held(fake)
        hourly(24)
        let_go = fake.method(:release)
        payer = nina
        fake.define_singleton_method(:release) { |id| let_go.call(id).tap { payer.update_columns(switched_off_at: Time.current) } }
        hourly(2)
        assert_equal [ "failed", "not_finished", [], 0 ], [ *tries.sole.values_at(:status, :failure_code), fake.held, told.count ]
      end
    end

    test "the package was waiting to renew by itself: the hold is let go, then it renews once, and nobody is asked to buy it" do
      with_payments do |fake|
        first = Buy.new(PackageLink.create!(coach_profile: daniel, package: @package), nina, now: Time.current).call
        fake.captured.clear
        travel 11.minutes
        mended = wont_take(fake)
        assert_equal "card_hold_unavailable", refused { buy(**yes_another(@package, nina)).call }
        by_hand = tries.last
        create_confirmed(learner: :nina, starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 12:00"))
        hourly(24)
        assert_nil first.reload.renewed_at, "her card isn't asked while the other hold may be taken"
        let_go = fake.method(:release)
        fake.define_singleton_method(:release) { |id| let_go.call(id).tap { mended.call } }
        hourly(4)
        assert_equal [ "failed", "not_finished" ], by_hand.reload.values_at(:status, :failure_code)
        assert_nil told.sole.data["link_url"]
        assert_empty on_home.coaches.find { _1.name == "Daniel Reyes" }.not_renewed, "it renewed, so there is nothing to say"
        assert_equal [ [ [ first.reload.renewal.intent_id, 19_000 ] ], [] ], [ fake.captured, fake.held ]
      end
    end
  end
end
