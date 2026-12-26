require "test_helper"
require "support/own_connections"

# Two students taking a promo code's last use at the same moment (spec, "Promo codes", rule 13 and "A coach's
# code on a package"). Each has its own database connection, as for real, so this test runs outside a
# transaction and clears up after itself. Mei's code LAST1 can be used once in all.
module Packages
  class BuyPromoCodeLocksTest < ActiveSupport::TestCase
    include OwnConnections

    self.use_transactional_tests = false

    def mei = coach_profiles(:mei)

    setup do
      travel_to t("2026-12-12 08:45")
      @users = %w[wei.ling jun.hao].map { User.create!(email: "#{_1}@example.sg", name: _1.titleize, password: "correct-horse", roles: []) }
      @package = Package.create!(coach_profile: mei, sport: sports(:tennis), hours: 10, price_cents: 95_500)
      @links = @users.map { PackageLink.create!(coach_profile: mei, package: @package, payer: _1) }
      @code = PromoCode.create!(code: "LAST1", coach_profile: mei, percent_off: 10, packages: true, weekly_weeks: 1, max_uses: 1)
    end

    teardown do
      finish_threads
      purchases = PackagePurchase.where(package_id: @package.id)
      PromoCodeUse.where(promo_code_id: @code.id).delete_all
      CreditBatch.where(package_purchase_id: purchases.select(:id)).delete_all
      purchases.delete_all
      Notification.where(user_id: @users.map(&:id) + [ mei.user_id ]).delete_all
      @code.delete
      @links.each(&:delete)
      @package.delete
      [ CoachStudent.where(payer: @users), Learner.where(user: @users) ].each(&:delete_all)
      @users.each(&:delete)
    end

    test "two students who buy with a code's last use at once: one gets it, the other is refused and buys nothing" do
      go = gate
      busy = hold_lock_of(mei, go)
      answers = Queue.new
      tries = @users.zip(@links).map do |user, link|
        on_its_own_connection do
          answers << Buy.new(link, user, now: Time.current, promo_code: "LAST1").call.status
        rescue Requests::Refused => e
          answers << e.message
        end
      end
      # Both have read the page and now wait for Mei's lock, where the code is read again and counted.
      wait_until("both wait for the coach's lock") { waiting_for_a_coach == 2 }
      go << true

      assert [ busy, *tries ].all? { _1.join(15) }, "something is still waiting for a lock"
      assert_equal [ "LAST1 has been used as many times as it allows.", "paid" ], Array.new(2) { answers.pop }.sort
      assert_equal 1, @code.uses.counted.count
      assert_equal [ 9550 ], PackagePurchase.where(package_id: @package.id).pluck(:promo_off_cents)
      assert_equal 1, CreditBatch.where(coach_profile_id: mei.id, payer_id: @users.map(&:id)).count
    end
  end
end
