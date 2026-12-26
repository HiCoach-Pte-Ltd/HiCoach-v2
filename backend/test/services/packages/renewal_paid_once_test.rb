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
    # yes_another: she has said "Buy another" to whatever she still has (M257).
    public def by_hand(service = Buy, link: new_link, **more)
      service.new(link, sarah, now: Time.current, auto_renew: true, **yes_another(@package, sarah), **more)
    end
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
        travel 11.minutes
      end
    end

    # Another payment opened while this one is open, as before a press settled those through every link for the package.
    def beside(open)
      open.update_columns(status: "failed")
      yield.tap { open.update_columns(status: "starting") }
    end

    # A lesson that takes all of a package's credit; renewing is asked for, and not run yet.
    public def take_all(day = 20, status: "confirmed")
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

    # --- Her booked lessons take it all at once, and her phone never shows that she paid (M219) --------------

    # Pay on a page she has open: no yes to anything yet.
    def pay(service = Buy, link: new_link) = service.new(link, sarah, now: Time.current)
    def asked(&) = assert_raises(Requests::Refused, &).then { [ _1.code, _1.message ] }

    test "lessons booked before take the whole package, so it renews at once: the other link takes no third S$190" do
      with_payments do |fake|
        lesson = take_all
        travel_to t("2026-12-12 09:00")
        by_hand.call
        travel 1.second # the renewal is the newer one
        perform_enqueued_jobs
        assert_equal [ [ 19_000, 19_000 ], 120 ], [ fake.captured.map(&:last), lesson.credit_uses.sum(:minutes) ]

        travel 2.minutes
        assert_equal [ "package_have_some", "This package just renewed by itself, at 9:00 am, and you have 2 h of it left. " \
                                            "Are you sure you want to buy another? Nothing has been taken." ], asked { pay.call }
        assert_equal 2, fake.captured.size
        by_hand.call
        assert_equal 3, fake.captured.size
      end
    end

    test "that renewal was declined, so HiCoach sent her a link to buy it again: it isn't refused" do
      with_payments do |fake|
        take_all
        bought = Buy.new(new_link, sarah, now: Time.current, auto_renew: true).call
        fake.decline_with = "insufficient_funds"
        perform_enqueued_jobs { Renew.new(bought, now: Time.current).call }
        assert_equal 1, told("package_renewal_declined").count
        fake.decline_with = nil
        travel 1.minute
        by_hand.call
        assert_equal [ 19_000, 19_000 ], fake.captured.map(&:last)
      end
    end

    # --- It renewed while she had its page open, and she presses there (M256) -----------------------------

    # She has the first, Daniel accepts her request for all of it at 9:00 am, and it renews by itself.
    def renewed_at_nine(fake)
      first = first_package(fake)
      request = take_all(status: "waiting_for_coach")
      travel_to t("2026-12-12 09:00:20")
      perform_enqueued_jobs { Requests::AcceptBooking.new(daniel, request, now: Time.current).call }
      first.reload.renewal.tap do |renewal|
        assert_equal [ [ "paid", Time.current ], [ [ renewal.intent_id, 19_000 ] ] ], [ renewal.values_at(:status, :paid_at), fake.captured ]
      end
    end

    # Every way to pay, on the page she had open.
    def presses = [ -> { pay.call }, -> { pay.start }, -> { pay(PayNow).start } ]

    test "it renewed minutes ago: her card, the bank's form and PayNow take nothing before she says yes, and she reads that it renewed" do
      with_paynow do |fake|
        renewal = renewed_at_nine(fake)
        [ "2026-12-12 09:01", "2026-12-12 09:10:20" ].each do |time|
          travel_to t(time)
          presses.each do |press|
            assert_equal [ "package_have_some", "This package just renewed by itself, at 9:00 am, and you have 2 h of it left. " \
                                                "Are you sure you want to buy another? Nothing has been taken." ], asked(&press)
          end
        end
        assert_equal [ [ renewal.intent_id, 19_000 ] ], fake.captured
        assert_equal 2, PackagePurchase.where(payer: sarah).count, "no try was begun"

        by_hand.call
        assert_equal [ 19_000, 19_000 ], fake.captured.map(&:last), "she wants it a second time"
      end
    end

    test "it renewed, and its money has gone back since: she buys it at once" do
      with_payments do |fake|
        CardRefund.create!(package_purchase: renewed_at_nine(fake), amount_cents: 19_000, status: "done")
        travel 1.minute
        by_hand.call
        assert_equal 2, fake.captured.size
      end
    end

    test "it renewed: another package, and another student's same one, are sold at once" do
      with_payments do |fake|
        renewed_at_nine(fake)
        travel 1.minute
        five = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 5, price_cents: 45_000, expiry_weeks: 4)
        by_hand(link: PackageLink.create!(coach_profile: daniel, package: five)).call
        give_card(users(:marcus))
        Buy.new(new_link, users(:marcus), now: Time.current).call
        assert_equal [ 19_000, 45_000, 19_000 ], fake.captured.map(&:last)
      end
    end

    # She has the package twice. One renewed a moment ago, and her bank wants her to approve the renewal of the other.
    test "the link HiCoach sent her to approve a renewal works, though the same package renewed by itself a minute before" do
      with_payments do |fake|
        first = first_package(fake)
        second = by_hand.call
        take_all
        travel 11.minutes
        Renew.new(first.reload, now: Time.current).call
        take_all(21)
        travel 1.minute
        fake.needs_action = true
        Renew.new(second.reload, now: Time.current).call
        fake.needs_action = false
        assert_equal [ second, first.reload.renewal ].map { [ _1.intent_id, 19_000 ] }, fake.captured
        sent = PackageLink.find_by_code(told("package_renewal_needs_approval").sole.data["link_url"].split("/").last)

        assert_match "just renewed by itself", asked { pay.call }.last, "any other link"
        assert_match "You still have 2 h of this package.", asked { pay(link: sent).call }.last, "on this one it is only about what she has"
        assert_predicate by_hand(link: sent).call, :paid?
        assert_equal 3, fake.captured.size
      end
    end

    test "such a link takes nothing more once that renewal was paid after all" do
      with_payments do |fake|
        renewal = renewed_at_nine(fake)
        link = new_link
        Notify.record(user: sarah, kind: "package_renewal_needs_approval", data: { purchase_id: renewal.renewed_from_id, link_url: link.url })
        travel 1.minute
        assert_match "just renewed by itself", asked { pay(link: link).call }.last
        assert_equal 1, fake.captured.size
      end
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

    test "a renewal is still held on her card when a payment by hand is paid: the hold is let go, not taken as well" do
      with_payments do |fake|
        first = first_package(fake)
        take_all
        Buy.stub(:settle, ->(*, **) { raise Payments::Unavailable, "the server stopped" }) do
          assert_raises(Payments::Unavailable) { Renew.new(first, now: Time.current).call }
        end
        renewal = first.reload.renewal
        assert_equal [ [ renewal.intent_id, 19_000 ] ], fake.held
        travel 1.second # the one by hand is the newer
        second = beside(renewal) { by_hand.call }
        assert_paid_once(fake, second)
        assert_equal [ "failed", Buy::BOUGHT_BY_HAND ], renewal.reload.attributes.values_at("status", "failure_code")
      end
    end

    # As today; M278 waits for Joshua: whether credit bought by hand should pay such a debt too.
    test "she comes to owe for a lesson while her bank approves a payment by hand: its credit doesn't pay that, only a renewal's does" do
      with_payments do |fake|
        intent = by_hand.start[:intent_id]
        lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-11 10:00"), ends_at: t("2026-12-11 11:00"), status: "completed")
        owed = UnpaidCharge.create!(lesson: lesson, payer: sarah, amount_cents: 8000, reason: "declined")
        fake.approve(intent)
        purchase = by_hand(link: PackagePurchase.find_by!(intent_id: intent).package_link).finish(intent)
        assert_equal [ 120, 8000, nil ], [ left[purchase], owed.reload.amount_cents, owed.paid_at ]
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

    # --- Paid by hand in the very moment the renewal asks --------------------------------------------------

    # The renewal asks Airwallex about her open payment and the answer times out; meanwhile that payment is finished.
    { "her page" => ->(test, link, open) { test.by_hand(link: link).finish(open.intent_id) },
      "Airwallex's message" => ->(_test, _link, open) { Buy.settle(PackagePurchase.find(open.id), now: Time.current) } }.each do |who, finishes|
      test "Airwallex doesn't answer the renewal while #{who} finishes her payment by hand: nothing renews" do
        with_payments do |fake|
          first = first_package(fake)
          link = new_link
          open = PackagePurchase.find_by!(intent_id: by_hand(link: link).start[:intent_id])
          take_all
          fake.approve(open.intent_id)
          test, asked = self, false
          fake.define_singleton_method(:intent) do |id|
            next super(id) if asked

            asked = true
            test.travel 1.second
            finishes.call(test, link, open)
            raise Payments::Unavailable, "timed out"
          end
          RenewPackageJob.perform_now(first.id)
          assert_equal [ "failed", "bought_by_hand" ], first.reload.renewal.values_at(:status, :failure_code)
          assert_paid_once(fake, open)
        end
      end
    end

    test "two payments by hand are open, one was approved and the other can't be cancelled just then: nothing renews" do
      with_payments do |fake|
        first = first_package(fake)
        begin_one = -> { travel(1.second) || PackagePurchase.find_by!(intent_id: by_hand.start[:intent_id]) }
        approved = begin_one.call
        other = beside(approved) { begin_one.call }
        take_all
        fake.approve(approved.intent_id)
        fake.define_singleton_method(:release) { |_id| raise Payments::Unavailable, "not just now" }
        RenewPackageJob.perform_now(first.id)
        assert_equal [ "paid", "starting" ], [ approved, other ].map { _1.reload.status }
        fake.singleton_class.remove_method(:release)
        fake.approve(other.intent_id)
        assert_equal Copy.refusal("package_stopped"), refusal { by_hand(link: other.package_link).finish(other.intent_id) }
        assert_paid_once(fake, approved)
      end
    end

    # Her last hour is booked, and the package renews, while Airwallex is opening the payment she pressed for.
    { "PayNow" => [ PayNow, :start, :start_payment ], "the bank's form" => [ Buy, :start, :start_payment ], "Pay" => [ Buy, :call, :create_payment ] }
      .each do |what, (service, press, opens)|
      test "it renews while Airwallex is opening the payment for #{what}: that payment is cancelled and she is never shown it" do
        with_paynow do |fake|
          first = first_package(fake)
          test, begun, opened = self, false, nil
          fake.define_singleton_method(opens) do |**asked|
            next super(**asked) if begun # the renewal's own

            begun = true
            test.travel 1.second
            test.take_all
            RenewPackageJob.perform_now(first.id)
            super(**asked).tap { opened = _1.respond_to?(:intent_id) ? _1.intent_id : _1 }
          end
          link = new_link
          assert_equal Copy.refusal("package_renewed"), refusal { by_hand(service, link: link).public_send(press) }
          assert_equal "CANCELLED", fake.intent(opened).status
          assert_equal opened, PackagePurchase.find_by!(package_link: link).intent_id
          assert_paid_once(fake, first.reload.renewal)
        end
      end
    end

    test "it renews while her bank is asked about the payment she pressed for, and the bank says no: she reads that it renewed, not that her card was declined" do
      with_payments do |fake|
        first = first_package(fake)
        test, begun = self, false
        fake.define_singleton_method(:confirm_hold) do |id, **asked|
          next super(id, **asked) if begun # the renewal's own

          begun = true
          test.travel 1.second
          test.take_all
          RenewPackageJob.perform_now(first.id)
          Payments::Hold.new(status: "declined", failure_code: "issuer_declined")
        end
        assert_equal Copy.refusal("package_renewed"), refusal { by_hand.call }
        assert_paid_once(fake, first.reload.renewal)
      end
    end

    test "Airwallex won't cancel that payment either: she isn't shown it, and money that comes all the same goes back" do
      with_paynow do |fake|
        first = first_package(fake)
        test, begun = self, false
        fake.define_singleton_method(:start_payment) do |**asked|
          next super(**asked) if begun

          begun = true
          test.travel 1.second
          test.take_all
          RenewPackageJob.perform_now(first.id)
          super(**asked)
        end
        fake.define_singleton_method(:release) { |_id| raise Payments::Unavailable, "not just now" }
        link = new_link
        assert_raises(Payments::Unavailable) { by_hand(PayNow, link: link).start }
        fake.singleton_class.remove_method(:release)
        open = PackagePurchase.find_by!(package_link: link)
        pay_paynow(fake, open.intent_id)
        Buy.settle(open, now: Time.current)
        assert_paid_once(fake, first.reload.renewal, besides: [ open ])
      end
    end

    # The renewal read her try before its payment was written on it, and gives it up after.
    test "a try given up as its payment is written on it has that payment cancelled" do
      with_payments do |fake|
        link, read_before = new_link, nil
        fake.define_singleton_method(:start_payment) do |**asked|
          read_before = PackagePurchase.find_by!(package_link: link)
          super(**asked)
        end
        intent_id = by_hand(link: link).start[:intent_id]
        assert_nil read_before.intent_id
        Buy.give_up(read_before, "package_renewed", now: Time.current)
        assert_equal "CANCELLED", fake.intent(intent_id).status
        assert_equal [ "failed", "package_renewed" ], read_before.reload.values_at(:status, :failure_code)
      end
    end

    # --- What she reads and hears ---------------------------------------------------------------------------

    LATE = "A payment for this package is still being checked with the bank. Until we know what became of it, nothing more is taken for this package. " \
           "We tell you then.".freeze
    LATE_NOTICE = "A payment for your 2 hours of tennis with Daniel is still being checked with the bank. Until we know what became of it, " \
                  "nothing more is taken for this package. We tell you then.".freeze

    def waiting_told = told("package_renewal_waiting").order(:created_at).map { Push::Words.for(_1).body }
    def refusal(&) = assert_raises(Requests::Refused, &).message
    def on_home = Student::Home.new(sarah, now: Time.current).coaches.find { _1.name == "Daniel Reyes" }.not_renewed.map(&:line)

    test "Airwallex can't be asked about her renewal for 3 days: she hears after one, once, and again when it is known" do
      with_payments do |fake|
        first = first_package(fake)
        take_all
        fake.define_singleton_method(:capture) { |*| raise Payments::Unavailable, "not now" }
        hourly
        fake.define_singleton_method(:intent) { |_id| raise Payments::Unavailable, "500" }
        assert_match(/If it takes longer than a day, we tell you\.\z/, refusal { by_hand.call })
        22.times { hourly }
        assert_empty waiting_told + on_home
        49.times { hourly }
        assert_equal [ [ LATE_NOTICE ], LATE, [ LATE_NOTICE ] ], [ waiting_told, refusal { by_hand.call }, on_home ]

        %i[intent capture].each { fake.singleton_class.remove_method(_1) }
        fake.capture(first.reload.renewal.intent_id, 19_000)
        assert_paid_once(fake, first.renewal)
        assert_equal [ 1, [ LATE_NOTICE ], [] ], [ told("package_renewed").count, waiting_told, on_home ]
      end
    end

    test "a renewal that can't be finished once her account, or the coach's, is switched off: neither charges nor tells her" do
      { sarah => [ Renew::WAITING_KIND, *Renew::NOT_RENEWED ], daniel.user => Renew::NOT_RENEWED }.each do |off, kinds|
        ActiveRecord::Base.transaction do
          with_payments do |fake|
            first_package(fake)
            take_all
            fake.define_singleton_method(:capture) { |*| raise Payments::Unavailable, "not now" }
            hourly
            fake.define_singleton_method(:intent) { |_id| raise Payments::Unavailable, "500" }
            off.update_columns(switched_off_at: Time.current)
            30.times { hourly }
            %i[intent capture].each { fake.singleton_class.remove_method(_1) }
            30.times { hourly }
            assert_equal [ [], [] ], [ fake.captured, fake.held ], off.name
            kinds.each { assert_empty told(_1), "#{off.name}: #{_1}" }
          end
          raise ActiveRecord::Rollback
        end
        travel_to t("2026-12-12 08:45")
      end
    end

    test "the renewal waits for a day on a payment she made by hand that Airwallex can't be asked about: she hears that, and then that it was paid" do
      with_payments do |fake|
        first = first_package(fake)
        open = PackagePurchase.find_by!(intent_id: by_hand.start[:intent_id])
        fake.approve(open.intent_id)
        fake.define_singleton_method(:intent) { |id| id == open.intent_id ? raise(Payments::Unavailable, "500") : super(id) }
        take_all
        22.times { hourly }
        assert_empty waiting_told
        3.times { hourly }
        assert_equal [ [ LATE_NOTICE ], LATE, [ LATE_NOTICE ] ], [ waiting_told, refusal { by_hand.call }, on_home ]

        fake.singleton_class.remove_method(:intent)
        assert_paid_once(fake, open)
        assert_equal [ LATE_NOTICE, "Your payment of S$190 for 2 hours of tennis with Daniel went through, and you have the credit." ], waiting_told
        assert_not told("package_bought_by_you").exists?([ "data ->> 'purchase_id' = ?", open.id.to_s ]), "she isn't told of one payment twice"
        assert_empty on_home
        assert_not_nil first.reload.renewed_at
      end
    end

    test "the renewal that stopped her payment is declined: she reads that it was stopped, and never that she has the credit" do
      with_paynow do |fake|
        first_package(fake)
        links = Array.new(2) { new_link }
        form = PackagePurchase.find_by!(intent_id: by_hand(link: links.first).start[:intent_id])
        code = beside(form) { PackagePurchase.find_by!(intent_id: by_hand(PayNow, link: links.last).start[:intent_id]) }
        take_all
        fake.decline_with = "issuer_declined"
        hourly
        assert_equal 1, told("package_renewal_declined").count
        assert_equal "This payment was stopped because the package was about to renew by itself. Nothing was taken for it.",
                     refusal { by_hand(link: links.first).finish(form.intent_id) }
        pay_paynow(fake, code.intent_id)
        assert_equal "This payment was stopped because the package was about to renew by itself. It gave you no credit, and it is going back to you in full.",
                     refusal { by_hand(link: links.last).finish(code.intent_id) }
        3.times { hourly }
        assert_equal [ [ code.intent_id, 19_000 ] ], fake.refunds.values.map { _1.values_at(:intent_id, :amount_cents) }
        assert_equal 1, CreditBatch.where(payer: sarah, coach_profile: daniel, source: "package").where.not(package_purchase: nil).where("minutes = 120").count
      end
    end

    test "with some of the first still free, the app says before she buys another that it renews too, in its last hour in Home's words" do
      # What a weekly lesson still asked for adds to the line: RenewsAgainTest.
      RecurringSeries.where(payer: sarah, status: "waiting_for_coach").update_all(status: "declined")
      with_payments do |fake|
        first = first_package(fake)
        line = -> { Student::App::PackageLinkScreen.new(PackageLinks::Page.new(new_link, sarah, now: Time.current)).call.dig(:buy, :payment_line) }
        alone = "S$190 is taken from your card now for 2 hours of tennis with Daniel."
        assert_equal "You already have this package, and it renews automatically. Once its last hour is booked, S$190 is taken from your card. #{alone}",
                     line.call, "2 hours left"
        create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00"))
        last_hour = "It is down to its last hour: once that is booked, S$190 is taken from your card."
        assert_equal "You already have this package, and it renews automatically. #{last_hour} #{alone}", line.call
        assert_includes Student::Home.new(sarah, now: Time.current).coaches.flat_map(&:renewals).map(&:line), "Your 2 hours of tennis renews automatically. #{last_hour}"
        first.update!(auto_renew: false)
        assert_equal "You still have 1 h of this package. It expires on 9 Jan 2027. #{alone}", line.call
        first.update!(auto_renew: true)
        create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-21 10:00"), ends_at: t("2026-12-21 11:00"), status: "waiting_for_coach")
        booked_up = "You bought this package at 8:45 am, and lessons you have booked or asked for use all of its credit."
        once = "Buy it before Daniel accepts, and it takes the place of the renewal."
        assert_equal "#{booked_up} #{once} #{alone}", line.call, "all asked for: the one she buys stands in for it"
        first.update!(auto_renew: false)
        assert_equal "#{booked_up} #{alone}", line.call, "nothing was to renew"
        first.update!(auto_renew: true)
        @package.update!(price_cents: 20_000)
        assert_equal "#{booked_up} #{alone.sub("190", "200")}", line.call, "it wouldn't renew at the new price"
        @package.update!(price_cents: 19_000)
        # A lesson on her card would take the new credit too, so more than the price can be taken: nothing says that it takes the renewal's place.
        create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-22 10:00"), ends_at: t("2026-12-22 12:00"))
        assert_match(/credit\. With "Renew automatically" on, it (renews at once|can renew soon)/, line.call)
        assert_no_match(/takes the place/, line.call)
        assert_includes Student::Home.new(sarah, now: Time.current).coaches.flat_map(&:renewals).map(&:line),
                        "Your 2 hours of tennis renews automatically. All of its credit is booked or asked for: once Daniel accepts what you asked for, S$190 is taken from your card."
      end
    end

    # --- A lesson cancelled after the package renewed -------------------------------------------------------

    def cancel(lesson) = Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call

    test "she cancels the lesson that made it renew: its 2 hours come back beside the new ones, and booking them again buys nothing" do
      with_payments do |fake|
        first = first_package(fake)
        lesson = take_all
        hourly
        renewal = first.reload.renewal
        cancel(lesson)
        assert_equal({ first => 120, renewal => 120 }, left)
        take_all(21)
        assert_equal({ first => 0, renewal => 120 }, left)
        assert_paid_once(fake, renewal)

        take_all(22)
        hourly
        assert_equal [ 19_000, 19_000 ], fake.captured.map(&:last), "the new one renews once it is used up"
      end
    end

    test "the coach cancels it after the one she bought by hand stood in for the renewal: the same" do
      with_payments do |fake|
        first = first_package(fake)
        lesson = take_all(status: "waiting_for_coach")
        bought = by_hand.call
        Requests::AcceptBooking.new(daniel, lesson, now: Time.current).call
        hourly
        Lessons::CancelByCoach.new(daniel, lesson.reload, reason: "other", scope: "this_lesson", now: Time.current).call
        assert_equal({ first => 120, bought => 120 }, left)
        take_all(21)
        assert_paid_once(fake, bought)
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
        assert_equal "package_renewing_late", assert_raises(Requests::Refused) { by_hand.call }.code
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

    # Airwallex was down for an hour 4 days ago; the lesson was cancelled then, and is booked again today.
    test "a try from an earlier time doesn't count: the renewal has its whole day again" do
      with_payments do |fake|
        first = first_package(fake)
        lesson = take_all
        down = -> { fake.define_singleton_method(:create_payment) { |**| raise Payments::Unavailable, "down" } }
        down.call
        hourly
        cancel(lesson)
        fake.singleton_class.remove_method(:create_payment)
        96.times { hourly }
        take_all(21)
        down.call
        assert_empty(staff_heard { hourly })
        assert_empty told("package_renewal_stopped")
        fake.singleton_class.remove_method(:create_payment)
        hourly
        assert_paid_once(fake, first.reload.renewal)
      end
    end

    test "tries up to 6 hours apart are one wait, a minute more starts it afresh" do
      with_payments do |fake|
        first = first_package(fake)
        { 6.hours => true, 6.hours + 1.minute => false }.each do |apart, long|
          tries = 6.times.map { Time.current - (apart * _1) }.map do |at|
            first.dup.tap { |try| try.update!(renewed_from: first, package_link: nil, intent_id: nil, status: "failed", failure_code: "unavailable", paid_at: nil, created_at: at) }
          end
          assert_equal long, Renew.new(first, now: Time.current).tried_for_long?("unavailable"), apart.inspect
          tries.each(&:destroy!)
        end
      end
    end

    test "nor does a wait for a payment by hand from an earlier time: she isn't told that anything takes long" do
      with_paynow do |fake|
        first_package(fake)
        by_hand(PayNow).start
        lesson = take_all
        fake.define_singleton_method(:release) { |_id| raise Payments::Unavailable, "not just now" }
        hourly
        cancel(lesson)
        96.times { hourly }
        beside(PackagePurchase.find_by!(status: "starting")) { by_hand(PayNow).start }
        take_all(21)
        hourly
        assert_match(/usually have the new credit within an hour/, refusal { by_hand.call })
        assert_empty waiting_told
      end
    end
  end
end
