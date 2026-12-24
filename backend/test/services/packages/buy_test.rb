require "test_helper"

# Buying a package while things change around the payment (spec, "Lesson packages" and "Payment
# links"). Sarah Koh pays for Daniel's package of 10 hours of tennis in Airwallex's form.
module Packages
  class BuyTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)

    setup do
      travel_to now
      @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
      @link = PackageLink.create!(coach_profile: daniel, package: @package)
    end

    def buy(at: Time.current) = Buy.new(@link.reload, sarah, now: at)
    def credit = CreditBatch.where(payer: sarah, coach_profile: daniel)

    test "the login becomes a customer at Airwallex the first time it pays, and a purchase keeps the package as it was" do
      with_payments do |fake|
        assert_nil sarah.airwallex_customer_id
        setup = buy.start
        assert_equal sarah.reload.airwallex_customer_id, setup[:customer_id]
        assert_equal [ "SGD", "sandbox" ], setup.values_at(:currency, :env)
        assert_equal 95_500, fake.intent(setup[:intent_id]).amount_cents

        # The coach changes the package while the student is paying.
        @package.update!(price_cents: 99_000, expiry_weeks: 26, payout: "upfront")
        fake.approve(setup[:intent_id])
        purchase = buy.finish(setup[:intent_id])

        assert_equal [ "paid", 95_500, 95_500, 52, "per_lesson" ],
                     purchase.attributes.values_at("status", "price_cents", "charged_cents", "expiry_weeks", "payout")
        assert_equal [ [ setup[:intent_id], 95_500 ] ], fake.captured
        assert_equal [ 600, Date.new(2027, 12, 11) ], [ credit.sole.minutes, credit.sole.expires_on ]
        assert_empty CoachEarning.where(package_purchase: purchase)

        buy.finish(setup[:intent_id])   # as Airwallex's own message does
        message = Push::Words.new(Notification.where(user: sarah).sole).message
        assert_equal [ "Package bought", "/my/packages" ], [ message.title, message.address ]
        assert_equal "You bought 10 hours of tennis with Daniel: S$955 was charged to your card. 10 h of credit is left to book with Daniel. " \
                     "The credit lasts until 11 Dec 2027.", message.body
      end
    end

    # Spec, "Charging and credits", 6 (Joshua, 12 Dec 2026).
    test "the credit goes at once to the lessons she had already booked on her card, the soonest first" do
      later, sooner = %w[2026-12-22 2026-12-15].map { create_confirmed(learner: :sarah_koh, starts_at: t("#{_1} 10:00"), ends_at: t("#{_1} 16:00")) }
      with_mei = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00"),
                                  coach_profile: coach_profiles(:mei))
      with_payments do |fake|
        intent_id = buy.start[:intent_id]
        fake.approve(intent_id)
        assert_equal [ 0, 0 ], [ sooner, later ].map { _1.reload.reserved_credit_minutes }

        purchase = buy.finish(intent_id)

        # 10 hours: all 6 of Tuesday's lesson, and 4 of the 6 a week later. The rest of that one stays on the card.
        assert_equal [ 360, 240, 0 ], [ sooner, later, with_mei ].map { _1.reload.reserved_credit_minutes }
        assert_equal [ 0, 16_000 ], [ sooner, later ].map { Lessons::Payment.new(_1, now: Time.current).card_cents }
        assert_equal 0, purchase.credit_batch.left_minutes
        # Finishing again, as Airwallex's own message does, changes nothing.
        buy.finish(intent_id)
        assert_equal [ 360, 240 ], [ sooner, later ].map { _1.reload.reserved_credit_minutes }
      end
    end

    # The card is already charged by then, so the credit must be given whatever happens to the lessons.
    test "a purchase that was paid for keeps its credit when handing it to the booked lessons fails" do
      lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
      with_payments do |fake|
        intent_id = buy.start[:intent_id]
        fake.approve(intent_id)
        purchase = nil
        Credits::Settle.stub(:new, ->(*, **) { raise "settle is down" }) do
          assert_error_reported(RuntimeError) { purchase = buy.finish(intent_id) }
        end

        assert_equal [ "paid", 600 ], [ purchase.reload.status, purchase.credit_batch.left_minutes ]
        assert_equal [ [ intent_id, 95_500 ] ], fake.captured
        assert_equal 0, lesson.reload.reserved_credit_minutes
      end
    end

    test "starting again gives up the earlier try, and finishing twice gives the credit once" do
      with_payments do |fake|
        first = buy.start[:intent_id]
        second = buy.start[:intent_id]
        assert_equal [ first ], fake.released
        assert_equal %w[failed starting], PackagePurchase.where(package_link: @link).pluck(:status).sort

        fake.approve(second)
        buy.finish(second)
        buy.finish(second)
        assert_equal 1, credit.count
        assert_equal [ [ second, 95_500 ] ], fake.captured
        assert_raises(Requests::Refused) { buy.finish(first) }
        # Bought: the form has nothing to open, and nothing more is asked of the card.
        assert_equal({ done: true }, buy.start)
        assert_equal [ [ second, 95_500 ] ], fake.captured
        assert_empty fake.held
      end
    end

    # One try per link at a time (the two-at-once tests are web/package_link_buy_locks_test.rb): the
    # link's lock is the database connection's, so every way out of a try must give it back.
    test "however a try ends, the link is let go for the next one" do
      give_card(sarah)
      # The link's own lock. The coach's lock, which a purchase is made under, lasts until its transaction ends:
      # in a test that is the test's own, so it is not counted here.
      held = lambda do
        ActiveRecord::Base.connection.select_value(ActiveRecord::Base.sanitize_sql([
          "SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND pid = pg_backend_pid() " \
          "AND (classid::bigint << 32 | objid::bigint) = hashtextextended(?, 0)", "package_link:#{@link.id}" ]))
      end
      with_payments do |fake|
        fake.decline_with = "card_declined"
        assert_equal "package_card_declined", assert_raises(::Requests::Refused) { buy.call }.code
        fake.decline_with = nil
        fake.needs_action = true
        assert_equal "package_needs_approval", assert_raises(::Requests::Refused) { buy.call }.code
        fake.down = true
        assert_equal "card_hold_unavailable", assert_raises(::Requests::Refused) { buy.call }.code
        assert_raises(Payments::Unavailable) { buy.start }
        fake.down = false
        fake.define_singleton_method(:confirm_hold) { |*, **| raise "the server fell over" }
        assert_raises(RuntimeError) { buy.call }
        assert_equal 0, held.call
        assert_empty PackagePurchase.where(package_link: @link, status: "paid")
        assert_empty fake.held
      end
    end

    test "a link that closes while the student is paying takes nothing" do
      with_payments do |fake|
        intent_id = buy.start[:intent_id]
        @package.update!(status: "paused")
        fake.approve(intent_id)

        error = assert_raises(Requests::Refused) { buy.finish(intent_id) }
        assert_equal "package_link_closed", error.code
        assert_equal [ intent_id ], fake.released
        assert_empty fake.captured
        assert_empty credit
      end
    end

    test "when Airwallex can't be reached nothing is recorded as paid, and the hourly check finishes it" do
      with_payments do |fake|
        intent_id = buy.start[:intent_id]
        fake.approve(intent_id)
        fake.down = true
        assert_raises(Payments::Unavailable) { buy.finish(intent_id) }
        assert_empty credit

        # Too soon: Airwallex's own message usually settles it first.
        fake.down = false
        Buy.sweep(now: now + 9.minutes)
        assert_empty credit

        travel_to now + 1.hour
        PackageCreditsJob.perform_now
        assert_equal 600, credit.sole.minutes
        assert_equal [ "paid", now + 1.hour ], PackagePurchase.sole.attributes.values_at("status", "paid_at")
      end
    end

    test "a payment nobody finished is asked about for 2 days, then given up" do
      with_payments do |fake|
        intent_id = buy.start[:intent_id]
        Buy.sweep(now: now + 47.hours)
        assert_equal "starting", PackagePurchase.sole.status
        assert_empty fake.released

        Buy.sweep(now: now + 49.hours)
        assert_equal [ "failed", "abandoned" ], PackagePurchase.sole.attributes.values_at("status", "failure_code")
        assert_equal [ intent_id ], fake.released
        assert_empty credit
      end
    end

    test "the form isn't offered while payments are off" do
      error = assert_raises(Requests::Refused) { buy.start }
      assert_equal "card_unavailable", error.code
    end

    # Joshua, 12 Dec 2026: no card of a switched-off account is charged.
    test "an account switched off after its bank approved the payment isn't charged: the hold is let go" do
      with_payments do |fake|
        intent_id = buy.start[:intent_id]
        fake.approve(intent_id)
        sarah.update_columns(switched_off_at: now)

        Buy.sweep(now: now + 11.minutes)
        assert_equal [ intent_id ], fake.released
        assert_empty fake.captured
        assert_empty credit
        assert_equal [ "failed", "account_switched_off" ], PackagePurchase.sole.attributes.values_at("status", "failure_code")
      end
    end

    # The buyer was signed in before the account was switched off, so the request still has them as on.
    def switched_off_since_sign_in = User.where(id: sarah.id).update_all(switched_off_at: now)

    test "a buy refused because the account was switched off says so, and doesn't blame the card" do
      give_card(sarah)
      with_payments do |fake|
        sarah.reload
        switched_off_since_sign_in
        error = assert_raises(Requests::Refused) { buy.call }
        assert_equal [ "account_switched_off", Identity::Access::SWITCHED_OFF ], [ error.code, error.message ]
        assert_empty fake.captured
        assert_empty fake.held
        assert_empty credit
      end
    end

    test "the form's payment refused because the account was switched off says so too" do
      with_payments do |fake|
        intent_id = buy.start[:intent_id]
        fake.approve(intent_id)
        switched_off_since_sign_in

        error = assert_raises(Requests::Refused) { buy.finish(intent_id) }
        assert_equal [ "account_switched_off", Identity::Access::SWITCHED_OFF ], [ error.code, error.message ]
        assert_equal [ [ intent_id ], [] ], [ fake.released, fake.captured ]
        assert_empty credit
      end
    end
  end
end
