require "test_helper"

# A coach's promo code on a package, across a change of HiCoach's fee (spec, "Promo codes", "A coach's code on
# a package", choices 27 and 28; "Changing the fee"). The first fee on a package is 3.6% + S$0.50 + S$0.50 an
# hour, so the lowest price of a 10-hour package is S$5.71. From Tue 5 Jan 2027 it is 5% + S$1 + S$0.75 an
# hour, and that lowest price is S$8.95.
module Packages
  class BuyPromoCodeFeeChangeTest < ActiveJob::TestCase
    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)
    def lisa = users(:lisa)
    def before = t("2027-01-04 21:00")
    def after = t("2027-01-05 09:00")

    setup do
      travel_to t("2026-12-22 10:00")
      @new = Fee.create!(percent_hundredths: 500, flat_cents: 200, package_flat_cents: 100, package_hour_cents: 75,
                         starts_at: t("2027-01-05 00:00"))
      CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
      give_card(sarah)
      travel_to before
    end

    def package(price_cents) = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: price_cents)
    def link_to(package) = PackageLink.create!(coach_profile: daniel, package: package)
    def code(word, off) = PromoCode.create!(code: word, coach_profile: daniel, packages: true, weekly_weeks: 1, amount_off_cents: off)
    def buy(link, typed, user: sarah) = Buy.new(link.reload, user, now: Time.current, promo_code: typed)
    def under_new_lowest = "LOWER would bring this package under S$8.95, the lowest price a 10-hour package can have, so it can't be used here."

    test "a discounted payment started before a fee change and approved after is taken at the old fee and the price the student pressed" do
      # S$50 with S$43 off leaves S$7: over the first fee's lowest price, under the new one.
      cheap = package(5000)
      link = link_to(cheap)
      low = code("LOWER", 4300)
      with_payments do |fake|
        setup = buy(link, "LOWER").start
        assert_equal 700, fake.intent(setup[:intent_id]).amount_cents

        travel_to after
        # Nobody could start this today.
        error = assert_raises(Requests::Refused) { buy(link_to(cheap), "LOWER", user: lisa).start }
        assert_equal [ "promo_code", under_new_lowest ], [ error.code, error.message ]

        fake.approve(setup[:intent_id])
        purchase = buy(link, "LOWER").finish(setup[:intent_id])
        # 3.6% of S$7 is S$0.26, plus S$0.50 and S$0.50 for each of the 10 hours: S$5.76.
        assert_equal [ "paid", Fees.first, 700, 124 ], [ purchase.status, purchase.fee, purchase.charged_cents, purchase.coach_cents ]
        assert_equal [ [ setup[:intent_id], 700 ] ], fake.captured
        assert_equal 1, low.uses.counted.count
      end
    end

    test "nothing is taken for a payment that would pay less than its own fee, and a free one covers it" do
      link = link_to(package(5000))
      low = code("LOWER", 4300)
      with_payments do |fake|
        setup = buy(link, "LOWER").start
        purchase = PackagePurchase.find_by!(intent_id: setup[:intent_id])
        # The quote allows no such purchase, so one is written past it: S$3 for 10 hours, when the fee is S$5.61.
        purchase.update_columns(promo_off_cents: 4700)
        fake.approve(setup[:intent_id])
        error = assert_raises(Requests::Refused) { buy(link, "LOWER").finish(setup[:intent_id]) }
        assert_equal [ Buy::LINK_CLOSED, "failed", Buy::LINK_CLOSED ], [ error.code, purchase.reload.status, purchase.failure_code ]
        assert_empty fake.captured
        assert_equal 0, low.uses.counted.count
      end

      pays = ->(due, fee) { PackagePurchase.new(hours: 10, price_cents: 5000, promo_off_cents: 5000 - due, fee_id: fee.id).covers_its_fee? }
      assert_equal [ true, false, false, true ], [ 0, 1, 570, 571 ].map { pays.(_1, Fees.first) }
      assert_equal [ true, false, true ], [ 0, 894, 895 ].map { pays.(_1, @new) }
    end

    test "a new try after the bank asked to approve is a purchase of its own: it takes the fee of its own day and the price the student pressed" do
      link = link_to(package(95_500))
      summer = code("SUMMER", 4000)
      with_payments do |fake|
        fake.needs_action = true
        assert_equal "package_needs_approval", assert_raises(Requests::Refused) { buy(link, "SUMMER").call }.code
        first = PackagePurchase.where(payer: sarah).sole
        assert_equal [ Fees.first, 91_500 ], [ first.fee, first.due_cents ]

        # The fee changes at midnight. She opens the bank's form the next morning.
        travel_to after
        setup = buy(link, "SUMMER").start
        second = PackagePurchase.find_by!(intent_id: setup[:intent_id])
        assert_equal [ @new, 91_500, second ], [ second.fee, fake.intent(setup[:intent_id]).amount_cents, summer.uses.counted.sole.package_purchase ]
        fake.approve(setup[:intent_id])
        paid = buy(link, "SUMMER").finish(setup[:intent_id])
        # 5% of S$915 is S$45.75, plus S$1 and S$0.75 for each of the 10 hours: S$54.25.
        assert_equal [ "paid", 91_500, 86_075, Fees.first ], [ paid.status, paid.charged_cents, paid.coach_cents, first.reload.fee ]
      end
    end

    test "a kept code that the new fee's lowest price no longer allows is refused with why, and the use comes back when she goes on without it" do
      link = link_to(package(5000))
      low = code("LOWER", 4300)
      with_payments do |fake|
        fake.needs_action = true
        assert_equal "package_needs_approval", assert_raises(Requests::Refused) { buy(link, "LOWER").call }.code
        travel_to after
        error = assert_raises(Requests::Refused) { buy(link, "LOWER").start }
        assert_equal [ "promo_code", under_new_lowest, 1 ], [ error.code, error.message, low.uses.counted.count ]
        setup = buy(link, nil).start
        assert_equal [ 5000, 0, @new ], [ fake.intent(setup[:intent_id]).amount_cents, low.uses.counted.count,
                                          PackagePurchase.find_by!(intent_id: setup[:intent_id]).fee ]
      end
    end
  end
end
