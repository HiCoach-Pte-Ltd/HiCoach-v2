require "test_helper"

# A package that renews by itself is paid once, also when the student buys it by hand around the same time (spec,
# "Lesson packages", "A package that renews is paid once"). Sarah Koh has 2 hours of tennis from Daniel for S$190, which
# renews once the last of it is booked.
module Packages
  class RenewalPaidOnceTest < ActiveJob::TestCase
    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)
    def told(kind) = Notification.where(user: sarah, kind: kind)
    def new_link = PackageLink.create!(coach_profile: daniel, package: @package)
    def by_hand(service = Buy, link: new_link, **more) = service.new(link, sarah, now: Time.current, auto_renew: true, **more)
    def left = CreditBatch.where(payer: sarah, coach_profile: daniel).to_h { [ _1.package_purchase, _1.left_minutes ] }

    setup do
      travel_to t("2026-12-12 08:45")
      @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 2, price_cents: 19_000, expiry_weeks: 4)
      give_card(sarah)
    end

    # Her first package, and some time after it.
    def first_package(fake)
      by_hand.call.tap do
        fake.captured.clear
        travel 1.minute
      end
    end

    # A lesson that takes all of a package's credit; renewing is asked for, and not run yet.
    def take_all(day = 20, status: "confirmed")
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-#{day} 10:00"), ends_at: t("2026-12-#{day} 12:00"), status: status)
    end

    def hourly(after = 1.hour)
      travel after
      PackageCreditsJob.perform_now
      CardRefundsJob.perform_now
    end

    def staff_heard(&) = capture_error_reports(Payments::Unavailable, &).map { _1.context[:package_purchase] }

    # Paid once: one new package for S$190, nothing still held, and what was taken for any other try (besides) all gone
    # back, once.
    def assert_paid_once(fake, purchase, besides: [])
      3.times { hourly }
      assert_equal [ purchase, *besides ].map { [ _1.intent_id, 19_000 ] }.sort, fake.captured.sort
      assert_equal besides.map { [ _1.intent_id, 19_000 ] }, fake.refunds.values.pluck(:intent_id, :amount_cents)
      assert_empty fake.held
      assert_equal "paid", purchase.reload.status
      assert_equal 2, PackagePurchase.paid.where(payer: sarah).count
    end

    # --- The last hours are in a request the coach hasn't answered ----------------------------------------

    test "she buys it by hand while her last hours wait on the coach, who then accepts: the package she bought stands in for the renewal" do
      with_payments do |fake|
        first = first_package(fake)
        request = take_all(status: "waiting_for_coach")
        bought = by_hand.call
        Requests::AcceptBooking.new(daniel, request, now: Time.current).call
        assert_paid_once(fake, bought)
        assert_equal({ first => 0, bought => 120 }, left)
        assert_equal [ false, true ], [ first, bought ].map { Renew.switchable?(_1.reload, now: Time.current) }

        take_all(21)
        hourly
        assert_equal [ 19_000, 19_000 ], fake.captured.map(&:last), "the one she bought renews in turn"
        assert_equal bought, PackagePurchase.where.not(renewed_from: nil).sole.renewed_from
      end
    end

    test "the same, and the coach declines: her hours come back beside the new ones, and booking them buys nothing" do
      with_payments do |fake|
        first = first_package(fake)
        request = take_all(status: "waiting_for_coach")
        bought = by_hand.call
        Requests::DeclineBooking.new(daniel, request, now: Time.current).call
        assert_equal({ first => 120, bought => 120 }, left)
        take_all(21)
        assert_paid_once(fake, bought)
      end
    end

    test "she unticks Renew automatically on the one she buys: neither renews" do
      with_payments do |fake|
        first_package(fake)
        request = take_all(status: "waiting_for_coach")
        bought = by_hand(auto_renew: false).call
        Requests::AcceptBooking.new(daniel, request, now: Time.current).call
        take_all(21)
        assert_paid_once(fake, bought)
      end
    end

    # Joshua, 11 Dec 2026: a package renews when its "Last credit is booked".
    test "with an hour of the first still free when she buys another, the first still renews once it is all booked" do
      with_payments do |fake|
        first = first_package(fake)
        create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00"))
        by_hand.call
        create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-21 10:00"), ends_at: t("2026-12-21 11:00"))
        hourly
        assert_equal [ 19_000, 19_000 ], fake.captured.map(&:last)
        assert first.reload.renewal.paid?
      end
    end

    test "a package she bought by hand, or another student's, leaves other packages renewing" do
      with_payments do |fake|
        first = first_package(fake)
        take_all(status: "waiting_for_coach")
        other = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 5, price_cents: 45_000)
        by_hand(link: PackageLink.create!(coach_profile: daniel, package: other)).call
        give_card(users(:marcus))
        Buy.new(new_link, users(:marcus), now: Time.current).call
        assert_nil first.reload.renewed_at
      end
    end

    # --- A payment by hand is open when it renews ---------------------------------------------------------

    { "the bank's form" => Buy, "a PayNow code" => PayNow }.each do |what, service|
      test "#{what} is open when the package renews: it can't be paid any more, and she is told why" do
        with_paynow do |fake|
          first = first_package(fake)
          link = new_link
          open = PackagePurchase.find_by!(intent_id: by_hand(service, link: link).start[:intent_id])
          travel 1.minute
          take_all
          hourly
          assert_equal [ "failed", "package_renewed" ], open.reload.values_at(:status, :failure_code)
          assert_equal "CANCELLED", fake.intent(open.intent_id).status
          error = assert_raises(Requests::Refused) { by_hand(link: link).finish(open.intent_id) }
          assert_equal [ "package_renewed", Copy.refusal("package_renewed") ], [ error.code, error.message ]
          assert_paid_once(fake, first.reload.renewal)
          assert by_hand.call.paid?, "she can buy another on purpose"
        end
      end
    end

    test "her bank approved it just before it renews: that payment is taken, and nothing renews" do
      with_payments do |fake|
        first = first_package(fake)
        open = PackagePurchase.find_by!(intent_id: by_hand.start[:intent_id])
        take_all
        fake.approve(open.intent_id)
        Renew.new(first, now: Time.current).call # its job, before Airwallex's message
        assert_paid_once(fake, open)
        assert_equal [ "failed", "bought_by_hand" ], first.reload.renewal.values_at(:status, :failure_code)
        assert_empty told("package_renewal_stopped") + told("package_renewed")
        assert Renew.switchable?(open.reload, now: Time.current)
      end
    end

    test "Airwallex can't cancel the payment she has open: her card isn't asked, and once she pays that one nothing renews" do
      with_paynow do |fake|
        first = first_package(fake)
        open = PackagePurchase.find_by!(intent_id: by_hand(PayNow).start[:intent_id])
        take_all
        fake.define_singleton_method(:release) { |_id| raise Payments::Unavailable, "not just now" }
        2.times { hourly }
        assert_equal [ [], nil ], [ fake.captured, first.reload.renewed_at ]
        assert_equal "starting", open.reload.status
        fake.singleton_class.remove_method(:release)
        pay_paynow(fake, open.intent_id)
        assert_paid_once(fake, open)
      end
    end

    # Paid all the same after it was given up: the bank's app took it, and the cancel came too late.
    test "PayNow money that arrives for a payment the renewal gave up goes back once, and she is told" do
      with_paynow do |fake|
        first = first_package(fake)
        link = new_link
        open = PackagePurchase.find_by!(intent_id: by_hand(PayNow, link: link).start[:intent_id])
        take_all
        hourly
        pay_paynow(fake, open.intent_id)
        2.times { Buy.settle(PackagePurchase.find(open.id), now: Time.current) }
        assert_equal "package_renewed_sent_back", assert_raises(Requests::Refused) { by_hand(link: link).finish(open.intent_id) }.code
        assert_paid_once(fake, first.reload.renewal, besides: [ open ])
      end
    end

    # A renewal given up, whose money turns out to have been taken after she bought the package by hand.
    test "a given up renewal turns out paid after she bought by hand: its money goes back once" do
      with_payments do |fake|
        first = first_package(fake)
        take_all
        fake.define_singleton_method(:confirm_hold) { |*, **| raise Payments::Unavailable, "down" }
        fake.define_singleton_method(:release) { |_id| raise Payments::Unavailable, "not just now" }
        hourly(1.minute)
        hourly
        renewal = first.reload.renewal
        assert_equal [ "starting", "not_finished" ], renewal.values_at(:status, :failure_code)
        fake.singleton_class.remove_method(:confirm_hold)
        bought = by_hand.call
        travel 1.minute
        fake.approve(renewal.intent_id)
        fake.capture(renewal.intent_id, 19_000)
        assert_paid_once(fake, bought, besides: [ renewal ])
        assert_equal [ "failed", "bought_by_hand" ], renewal.reload.values_at(:status, :failure_code)
      end
    end

    # --- Airwallex holds the price and won't take it ------------------------------------------------------

    test "a hold for a renewal that Airwallex won't take is let go after a day, she and staff are told once, and she can buy it" do
      with_payments do |fake|
        first = first_package(fake)
        take_all
        fake.define_singleton_method(:capture) { |*| raise Payments::Unavailable.new("not now", code: "provider_error", status: 400) }
        assert_empty(staff_heard { 24.times { hourly } })
        renewal = first.reload.renewal
        assert_equal [ "starting", 1 ], [ renewal.status, fake.held.size ]
        assert_equal "package_renewing", assert_raises(Requests::Refused) { by_hand.call }.code

        assert_equal([ renewal.id ], staff_heard { 5.times { hourly } })
        assert_equal [ "failed", "not_finished", [] ], [ *renewal.reload.values_at(:status, :failure_code), fake.held ]
        assert_equal [ "not_finished" ], told("package_renewal_stopped").map { _1.data["reason"] }
        fake.singleton_class.remove_method(:capture)
        assert_paid_once(fake, by_hand(link: PackageLink.find_by!(payer: sarah)).call)
      end
    end

    test "Airwallex takes the money after a day of not answering: she gets the credit, and nothing is let go" do
      with_payments do |fake|
        first = first_package(fake)
        take_all
        fake.define_singleton_method(:capture) { |*| raise Payments::Unavailable, "not now" }
        24.times { hourly }
        fake.singleton_class.remove_method(:capture)
        renewal = first.reload.renewal
        fake.capture(renewal.intent_id, 19_000)
        assert_empty(staff_heard { assert_paid_once(fake, renewal) })
        assert_empty told("package_renewal_stopped")
      end
    end

    test "Airwallex can't be asked about it after a day: staff hear every hour, and nobody pays a second time" do
      with_payments do |fake|
        first = first_package(fake)
        take_all
        fake.define_singleton_method(:capture) { |*| raise Payments::Unavailable, "not now" }
        24.times { hourly }
        fake.down = true
        renewal = first.reload.renewal
        assert_includes(staff_heard { hourly(2.hours) }, renewal.id)
        assert_equal "package_renewing", assert_raises(Requests::Refused) { by_hand.call }.code
        assert_empty told("package_renewal_stopped")
      end
    end

    test "Airwallex won't open a renewal's payment for a day: it ends, she and staff are told once" do
      with_payments do |fake|
        first = first_package(fake)
        take_all
        fake.define_singleton_method(:create_payment) { |**| raise Payments::Unavailable.new("bad customer", status: 400) }
        assert_empty(staff_heard { 24.times { hourly } })
        assert_equal(1, staff_heard { 5.times { hourly } }.size)
        assert_equal [ "not_finished" ], told("package_renewal_stopped").map { _1.data["reason"] }
        assert_not Renew.under_way?(@package, sarah, now: Time.current)
        assert_equal [ [], nil ], [ fake.captured, first.reload.renewal.intent_id ]
      end
    end
  end
end
