require "test_helper"

# When a package doesn't renew by itself, or only once (spec, "Lesson packages", Auto-renew: "A renewal is tried
# once. Besides a price rise, a change to the package's hours also asks the student first. A student stopped from
# booking isn't charged; they are told it didn't renew."). Sarah Koh has bought 2 hours of tennis from Daniel.
module Packages
  class RenewRefusalsTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper

    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)
    def told(kind) = Notification.where(user: sarah, kind: kind)

    setup do
      travel_to t("2026-12-12 08:45")
      @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 2, price_cents: 19_000, expiry_weeks: 4)
      give_card(sarah)
    end

    def buy(fake)
      Buy.new(PackageLink.create!(coach_profile: daniel, package: @package), sarah, now: Time.current, auto_renew: true).call
        .tap { fake.captured.clear }
    end

    # Books all of the package's credit, with nothing it asks for run yet.
    def use_up = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 12:00"))

    def assert_not_renewed(fake, purchase, reason)
      Renew.sweep(now: Time.current)
      assert_empty fake.captured
      assert_nil purchase.reload.renewal
      assert_equal [ reason ], told("package_renewal_stopped").map { _1.data["reason"] }
      Renew.sweep(now: Time.current + 1.hour)
      assert_equal 1, told("package_renewal_stopped").count, "it is tried once"
    end

    test "a change to the package's hours asks her first, with a link to buy it" do
      with_payments do |fake|
        purchase = buy(fake)
        use_up
        @package.update!(hours: 3)
        assert_not_renewed(fake, purchase, "price_changed")
        assert_match PackageLink.where(payer: sarah).sole.url, told("package_renewal_stopped").sole.data["link_url"]
      end
    end

    test "a price that HiCoach's fee has passed since isn't charged, and she is told" do
      with_payments do |fake|
        purchase = buy(fake)
        use_up
        @package.update_columns(price_cents: Fees.now.package_minimum_cents(2) - 1)
        assert_not_renewed(fake, purchase, "package_under_fee")
      end
    end

    test "credit that would last shorter than what she bought asks her first, before and after the last hour" do
      with_payments do |fake|
        @package.update!(expiry_weeks: 52)
        purchase = buy(fake)
        renews = -> { Student::Home.new(sarah, now: Time.current).coaches.flat_map(&:renewals).sole.line }
        @package.update!(expiry_weeks: 26)
        create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00"))
        Renew.sweep(now: Time.current)
        assert_equal "Your 2 hours of tennis with Daniel is down to its last hour. Bought again, its credit would last 26 weeks, not 52, so you are asked before anything is bought.",
                     told("package_renews_soon").sole.body
        assert_equal "Your 2 hours of tennis renews automatically. Bought again, its credit would last 26 weeks, not 52, so you are asked before anything is bought.", renews.call

        create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-20 11:00"), ends_at: t("2026-12-20 12:00"))
        assert_not_renewed(fake, purchase, "shorter_credit")
        assert_equal "Your 2 hours of tennis with Daniel didn't renew. Bought again, its credit lasts 26 weeks, not 52. You can buy it again.",
                     Push::Words.for(told("package_renewal_stopped").sole).body
      end
    end

    test "credit that lasts as long, or longer, renews by itself" do
      with_payments do |fake|
        purchase = buy(fake)
        @package.update!(expiry_weeks: 5)
        use_up
        Renew.sweep(now: Time.current)
        assert_equal [ [ 19_000 ], 5 ], [ fake.captured.map(&:last), purchase.reload.renewal.expiry_weeks ]
      end
    end

    test "a student stopped from booking isn't charged, and is told it didn't renew" do
      with_payments do |fake|
        purchase = buy(fake)
        use_up
        BookingStop.create!(user: sarah, stopped_by: users(:lisa), reason: "Didn't turn up", stopped_at: Time.current)
        assert_not_renewed(fake, purchase, "account_stopped")
      end
    end

    test "two renewals of the same package that were both asked for charge her once" do
      with_payments do |fake|
        purchase = buy(fake)
        use_up
        both = 2.times.map { Renew.new(PackagePurchase.find(purchase.id), now: Time.current) }
        both.each(&:call)
        assert_equal [ 19_000 ], fake.captured.map(&:last)
        assert_equal 1, PackagePurchase.where(renewed_from: purchase).count
      end
    end

    # Spec: "the new credit pays off their unpaid lessons with that coach in that sport".
    test "a renewal pays off what she owes in the package's sport only" do
      with_payments do |fake|
        purchase = buy(fake)
        lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-08 09:00"), ends_at: t("2026-12-08 10:00"),
                                  sport: Sport.create!(name: "Golf"), status: "completed")
        Payments::Unpaid.record(lesson, nil, now: lesson.ends_at)
        use_up
        Renew.sweep(now: Time.current)
        assert_equal "paid", purchase.reload.renewal.status
        assert_equal [ 8000, nil ], lesson.reload.unpaid_charge.values_at(:amount_cents, :paid_at)
        assert_equal 120, purchase.renewal.credit_batch.left_minutes
      end
    end

    # The server died, or Airwallex stopped answering, in the middle of a renewal.
    def cut_short(fake, at)
      purchase = buy(fake)
      use_up
      fake.define_singleton_method(at) { |*args, **options| (super(*args, **options) if at == :confirm_hold); raise Interrupt }
      assert_raises(Interrupt) { Renew.new(purchase, now: Time.current).call }
      fake.singleton_class.remove_method(at)
      assert_equal "starting", purchase.reload.renewal.status
      purchase.renewal
    end

    def hourly(after)
      travel after
      PackageCreditsJob.perform_now
    end

    test "a renewal the server died in before the card was asked: nothing is charged, and she is told once, with a link to buy it" do
      with_payments do |fake|
        renewal = cut_short(fake, :create_payment)
        hourly(5.minutes)
        assert_empty told("package_renewal_stopped"), "it may still be going on"
        3.times { hourly(1.hour) }
        assert_equal [ "failed", "not_finished" ], renewal.reload.values_at(:status, :failure_code)
        assert_empty fake.captured
        assert_match "The payment didn't go through, and nothing was charged. You can buy it again.",
                     Push::Words.for(told("package_renewal_stopped").sole).body
      end
    end

    test "a renewal the server died in once the card was held: she gets the credit and isn't told it stopped" do
      with_payments do |fake|
        renewal = cut_short(fake, :confirm_hold)
        2.times { hourly(1.hour) }
        assert_equal [ "paid", [ 19_000 ] ], [ renewal.reload.status, fake.captured.map(&:last) ]
        assert_equal [ 0, 1 ], [ told("package_renewal_stopped").count, told("package_renewed").count ]
      end
    end

    test "while Airwallex is down nothing is said, and she is told once it can say that nothing was held" do
      with_payments do |fake|
        purchase = buy(fake)
        use_up
        fake.define_singleton_method(:confirm_hold) { |*, **| raise Payments::Unavailable, "down" }
        Renew.sweep(now: Time.current)
        fake.singleton_class.remove_method(:confirm_hold)
        fake.down = true
        3.times { hourly(1.hour) }
        assert_empty told("package_renewal_stopped")
        fake.down = false
        2.times { hourly(1.hour) }
        assert_equal [ "failed", 1 ], [ purchase.reload.renewal.status, told("package_renewal_stopped").count ]
        assert_empty fake.captured
      end
    end

    test "Airwallex won't cancel it: she is told nothing until it has, and what turns held in the meantime is let go, never taken beside what she bought by hand" do
      with_payments do |fake|
        renewal = cut_short(fake, :create_payment)
        renewal.update!(intent_id: fake.create_payment(customer_id: sarah.airwallex_customer_id, amount_cents: 19_000, order_id: "x"))
        fake.define_singleton_method(:release) { |_id| raise Payments::Unavailable, "not just now" }
        2.times { hourly(1.hour) }
        assert_equal [ "starting", 0 ], [ renewal.reload.status, told("package_renewal_stopped").count ]

        link = PackageLink.create!(coach_profile: renewal.coach_profile, package: renewal.package, payer: sarah)
        assert Buy.new(link, sarah, now: Time.current).call.paid?
        fake.approve(renewal.intent_id)
        fake.singleton_class.remove_method(:release)
        2.times { hourly(1.hour) }
        assert_equal [ 19_000 ], fake.captured.map(&:last)
        assert_equal [ "failed", [ renewal.intent_id ] ], [ renewal.reload.status, fake.released ]
        assert_equal 1, CreditBatch.where(payer: sarah, package_purchase: PackagePurchase.where(package_link: link)).count
        assert_equal 1, told("package_renewal_stopped").count
      end
    end

    test "the bank wanted to approve it and Airwallex won't cancel: held after all, it is let go, as she was sent a link" do
      with_payments do |fake|
        purchase = buy(fake)
        use_up
        fake.needs_action = true
        fake.define_singleton_method(:release) { |_id| raise Payments::Unavailable, "not just now" }
        Renew.sweep(now: Time.current)
        fake.singleton_class.remove_method(:release)
        renewal = purchase.reload.renewal
        assert_equal [ "starting", 1 ], [ renewal.status, told("package_renewal_needs_approval").count ]
        fake.approve(renewal.intent_id)
        Buy.settle(renewal, now: Time.current) # Airwallex's message
        2.times { hourly(1.hour) }
        assert_equal [ "failed", "needs_approval", [] ], [ *renewal.reload.values_at(:status, :failure_code), fake.captured ]
        assert_empty told("package_renewal_stopped"), "she was told already"
      end
    end

    # She opens a link to the package that is renewing for her, and presses Pay: refused, and the page and the app say why.
    def assert_nothing_to_buy(link)
      page = PackageLinks::Page.new(link, sarah, now: Time.current)
      blocked = Student::App::PackageLinkScreen.new(page).call.dig(:buy, :blocked)
      assert_equal({ line: Copy.refusal("package_renewing"), button: nil, web_url: nil }, blocked)
      [ -> { Buy.new(link, sarah, now: Time.current).call }, -> { Buy.new(link, sarah, now: Time.current).start },
        -> { PayNow.new(link, sarah, now: Time.current).start } ].each do |press|
        assert_equal "package_renewing", assert_raises(Requests::Refused, &press).code
      end
    end

    test "her renewal is held and not finished yet, and she wants to buy the package by hand: nothing more is taken, and the renewal gives her the credit" do
      with_payments do |fake|
        Payments.stub(:paynow?, true) do
          renewal = cut_short(fake, :confirm_hold)
          link = PackageLink.create!(coach_profile: daniel, package: @package)
          assert_nothing_to_buy(link)
          # Only for her, and only this package.
          assert_not PackageLinks::Page.new(link, users(:marcus), now: Time.current).renewing?
          other = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 5, price_cents: 45_000)
          assert_not PackageLinks::Page.new(PackageLink.create!(coach_profile: daniel, package: other), sarah, now: Time.current).renewing?

          2.times { hourly(1.hour) }
          assert_equal [ "paid", [ 19_000 ] ], [ renewal.reload.status, fake.captured.map(&:last) ]
          assert_not PackageLinks::Page.new(link, sarah, now: Time.current).renewing?, "she can buy another once it has renewed"
        end
      end
    end

    test "her renewal is due and its job hasn't run, or Airwallex couldn't be reached: she can't buy the package by hand either, and is charged once" do
      with_payments do |fake|
        Payments.stub(:paynow?, true) do
          purchase = buy(fake)
          link = PackageLink.create!(coach_profile: daniel, package: @package)
          assert_not PackageLinks::Page.new(link, sarah, now: Time.current).renewing?, "she still has credit"
          use_up
          assert_nothing_to_buy(link)
          fake.down = true
          Renew.sweep(now: Time.current)
          fake.down = false
          assert_nothing_to_buy(link)
          hourly(1.hour)
          assert_equal [ "paid", [ 19_000 ] ], [ purchase.reload.renewal.status, fake.captured.map(&:last) ]
        end
      end
    end

    test "a renewal that didn't go ahead, or was turned off, leaves her free to buy the package by hand" do
      with_payments do |fake|
        renewal = cut_short(fake, :create_payment)
        2.times { hourly(1.hour) }
        assert_equal "failed", renewal.reload.status
        link = PackageLink.find_by!(payer: sarah, package: @package, claimed_at: nil)
        bought = Buy.new(link, sarah, now: Time.current).call
        assert bought.paid?

        create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-21 10:00"), ends_at: t("2026-12-21 12:00"))
        bought.reload.update!(auto_renew: false)
        travel 11.minutes
        assert Buy.new(PackageLink.create!(coach_profile: daniel, package: @package), sarah, now: Time.current).call.paid?
      end
    end

    test "two hourly jobs that both read the renewal tell her once, with one link" do
      with_payments do |fake|
        renewal = cut_short(fake, :create_payment)
        travel 1.hour
        both = Array.new(2) { PackagePurchase.find(renewal.id) }
        assert_difference -> { PackageLink.count }, 1 do
          both.each { Renew.new(_1.renewed_from, now: Time.current).cut_short(_1) }
        end
        assert_equal 1, told("package_renewal_stopped").count
      end
    end

    test "Airwallex's message that it was cancelled comes before the hourly job: she is told all the same, once" do
      with_payments do |fake|
        renewal = cut_short(fake, :create_payment)
        renewal.update!(intent_id: fake.create_payment(customer_id: sarah.airwallex_customer_id, amount_cents: 19_000, order_id: "x"))
        fake.intent_becomes(renewal.intent_id, "CANCELLED")
        Buy.settle(renewal, now: Time.current)
        assert_equal [ "failed", "cancelled" ], renewal.reload.values_at(:status, :failure_code)
        3.times { hourly(1.hour) }
        assert_equal [ "not_finished" ], told("package_renewal_stopped").map { _1.data["reason"] }
      end
    end

    test "the cancel's answer is lost: she is still told, once" do
      with_payments do |fake|
        renewal = cut_short(fake, :create_payment)
        renewal.update!(intent_id: fake.create_payment(customer_id: sarah.airwallex_customer_id, amount_cents: 19_000, order_id: "x"))
        fake.define_singleton_method(:release) { |id| super(id) && nil; raise Payments::Unavailable, "the answer was lost" }
        3.times { hourly(1.hour) }
        assert_equal [ "failed", 1 ], [ renewal.reload.status, told("package_renewal_stopped").count ]
      end
    end
  end
end
