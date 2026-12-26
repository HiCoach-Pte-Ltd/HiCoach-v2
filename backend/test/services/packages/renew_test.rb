require "test_helper"

# Package auto-renew (spec, "Lesson packages", Joshua, 11 Dec 2026). Sarah Koh buys Daniel's
# 10 hours of tennis with her saved card and books lessons with the credit.
module Packages
  class RenewTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper
    include ActionMailer::TestHelper

    def now = t("2026-12-12 08:45")
    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)

    setup do
      travel_to now
      @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    end

    def buy(fake, auto_renew: true, now: self.now)
      give_card(sarah) unless PaymentCard.active.exists?(user: sarah)
      purchase = Buy.new(PackageLink.create!(coach_profile: daniel, package: @package), sarah, now: now, auto_renew: auto_renew, **yes_another(@package, sarah)).call
      fake.captured.clear
      purchase
    end

    # Books lessons of `hours` hours each, one day after another, and runs what they ask for.
    def book(*hours)
      day = t("2026-12-14 09:00")
      hours.each do |h|
        perform_enqueued_jobs(only: RenewPackageJob) do
          create_confirmed(learner: :sarah_koh, starts_at: day, ends_at: day + h.hours)
        end
        day += 1.day
      end
    end

    def told(kind) = Notification.where(user: sarah, kind: kind)
    def credit = CreditBatch.where(payer: sarah, coach_profile: daniel, source: "package")

    test "nothing renews while HiCoach is closed for a short while; the hourly run does it afterwards" do
      with_payments do |fake|
        first = buy(fake)
        pause = Pause.create!(reason: "A fault", started_at: now)
        book(3, 3, 4)
        assert_nil first.reload.renewal

        pause.update!(ended_at: now)
        Renew.sweep(now: now)
        assert_equal "paid", first.reload.renewal.status
      end
    end

    test "a package that fails is reported and left for the next run; the next one renews, and nothing is bought twice" do
      other = Package.create!(coach_profile: coach_profiles(:mei), sport: sports(:tennis), hours: 10, price_cents: 80_000)
      with_payments do |fake|
        purchases = [ buy(fake), Buy.new(PackageLink.create!(coach_profile: other.coach_profile, package: other), sarah, now: now, auto_renew: true).call ]
        fake.captured.clear
        CreditBatch.where(package_purchase: purchases).update_all(paid_back_minutes: 600)
        bad, good = purchases.sort_by(&:id)
        real = Renew.method(:new)
        failing = ->(purchase, **with) { purchase == bad ? raise(KeyError) : real.call(purchase, **with) }
        reports = Renew.stub(:new, failing) { capture_error_reports(KeyError) { Renew.sweep(now: now) } }
        assert_equal [ bad.id ], reports.map { _1.context[:package_not_renewed] }
        assert_equal [ nil, "paid" ], [ bad, good ].map { _1.reload.renewal&.status }

        2.times { Renew.sweep(now: now) }
        assert_equal [ "paid", 2 ], [ bad.reload.renewal.status, fake.captured.size ]
      end
    end

    test "turned off on a page read before it renewed, the package that followed is off: its price stays taken, and no more is" do
      with_payments do |fake|
        first = buy(fake)
        book(10)
        second = first.reload.renewal
        AutoRenew.off(first)
        said = "Your 10 hours of tennis won't renew again. It had already renewed on Sat 12 Dec: S$955 was charged to your card."
        assert_equal [ said, false ], [ AutoRenew.notice(first), second.reload.auto_renew ]
        book(10)
        assert_equal [ [ 95_500 ], nil, 0 ], [ fake.captured.map(&:last), second.reload.renewal, CardRefund.count ]

        # "Turn on" on such a page turns nothing on, and never says that it renews.
        refused = assert_raises(Requests::Refused) { AutoRenew.on(first, sarah, now: now, shown_cents: nil) }
        assert_equal [ "package_renew_closed", false ], [ refused.code, second.reload.auto_renew ]
      end
    end

    test "a page two renewals old turns the last one off; one she bought by hand still renews" do
      with_payments do |fake|
        first = buy(fake)
        2.times { book(10) }
        last = first.reload.renewal.renewal
        travel 11.minutes # sooner, the same package isn't sold a second time
        by_hand = buy(fake, now: Time.current)
        AutoRenew.off(first)
        assert_equal [ false, true ], [ last.reload.auto_renew, by_hand.reload.auto_renew ]
        assert_match(/won't renew again\. It had already renewed on Sat 12 Dec: S\$955 was charged/, AutoRenew.notice(first))
      end
    end

    test "turned off while the card is being asked: it says so, and the new package doesn't renew" do
      with_payments do |fake|
        first = buy(fake)
        said = nil
        ask = fake.method(:confirm_hold)
        fake.stub(:confirm_hold, lambda { |*args, **with|
          AutoRenew.off(PackagePurchase.find(first.id))
          said = AutoRenew.notice(first)
          ask.call(*args, **with)
        }) { book(10) }
        assert_equal "Your 10 hours of tennis is renewing now: S$955 is taken if your card is accepted. It won't renew again after that.", said
        assert_equal [ "paid", false ], [ first.reload.renewal.status, first.renewal.auto_renew ]
      end
    end

    test "turned off after a renewal Airwallex wouldn't cancel: when it took that payment after all, it renews no more" do
      with_payments do |fake|
        first = buy(fake)
        fake.needs_action = true
        fake.stub(:release, ->(*) { raise Payments::Unavailable }) { book(10) }
        renewal = first.reload.renewal
        assert_equal [ "starting", "needs_approval" ], [ renewal.status, renewal.failure_code ]
        AutoRenew.off(first)
        fake.needs_action = false
        fake.intent_becomes(renewal.intent_id, "SUCCEEDED")
        Buy.settle(renewal.reload, now: now)
        assert_equal [ "paid", false ], [ renewal.reload.status, renewal.auto_renew ]
        fake.captured.clear
        book(10)
        assert_empty fake.captured
      end
    end

    test "with 1 hour left she is told once, and booking the last hour buys the package again with her card" do
      with_payments do |fake|
        first = buy(fake)
        assert first.auto_renew

        book(3, 3, 3)
        assert_equal [ 95_500 ], told("package_renews_soon").map { _1.data["price_cents"] }
        assert_empty fake.captured

        book(1)
        renewal = first.reload.renewal
        assert_equal [ "paid", 95_500, true ], [ renewal.status, renewal.charged_cents, renewal.auto_renew ]
        assert_equal [ [ renewal.intent_id, 95_500 ] ], fake.captured
        assert_equal [ 600, 600 ], credit.order(:added_at, :id).map(&:minutes)
        assert_equal 1, told("package_renews_soon").count
        assert_equal [ 95_500 ], told("package_renewed").map { _1.data["price_cents"] }
        assert Notification.exists?(user: daniel.user, kind: "package_bought", data: { payer_name: sarah.name, hours: 10, sport_name: "Tennis",
                                                                                     price_cents: 95_500, payout: "per_lesson" })

        # Running again, as the hourly job does, buys nothing more.
        Renew.sweep(now: Time.current)
        assert_equal 1, fake.captured.size
      end
    end

    # What the page says under "Renew automatically" before she buys, against what her card then pays.
    test "the page says she is asked first once the price is raised, and booking the last hour then takes nothing" do
      link = PackageLink.create!(coach_profile: daniel, package: @package)
      assert_match(/again, if Daniel's price is the same or lower\. If it has gone up, or the credit then lasts shorter, we ask you first\./, PackageLinks::Page.new(link, sarah, now: now).auto_renew_hint)
      with_payments do |fake|
        buy(fake)
        @package.update!(price_cents: 99_000)
        book(3, 3, 3)
        assert_equal [ "price_changed" ], told("package_renews_soon").map { _1.data["reason"] }, "not that it renews for the new price"

        book(1)
        assert_empty fake.captured
        assert_equal [ "price_changed", 99_000 ], told("package_renewal_stopped").sole.data.values_at("reason", "price_cents")
      end
    end

    test "the notice of a renewal counts the credit she has from another package too" do
      with_payments do |fake|
        buy(fake)
        give_credit(sarah, 300)
        book(3, 3, 3, 1)
        left = Credits.balance(payer_id: sarah.id, coach_profile_id: daniel.id, sport_id: sports(:tennis).id, now: Time.current).minutes
        assert_equal [ 900, 900 ], [ left, told("package_renewed").sole.data["minutes_left"] ]
      end
    end

    # hicoach.app gets no notice, so what Home says before the last hour must be what the card then pays.
    test "Home names the amount that booking the last hour then takes, also after Daniel lowered the price" do
      with_payments do |fake|
        buy(fake)
        @package.update!(price_cents: 90_000)
        book(3, 3, 3)
        assert_match(/once that is booked, S\$900 is taken from your card\.\z/, on_home.renewals.sole.line)
        book(1)
        assert_equal [ 90_000 ], fake.captured.map(&:last)
        assert_match(/ It last renewed on \w+ \d+ Dec for S\$900\.\z/, on_home.renewals.sole.line)
      end
    end

    # A renewal lasts as long as the package does now, which can be longer than the credit she bought before.
    test "the notice says until when the new credit lasts, and next year Home says which year it renewed in" do
      with_payments do |fake|
        @package.update!(expiry_weeks: 20)
        buy(fake)
        @package.update!(expiry_weeks: 26)
        book(3, 3, 3, 1)
        batch = PackagePurchase.where.not(renewed_from_id: nil).sole.credit_batch
        assert_equal 26.weeks.from_now.to_date, batch.expires_on
        assert_equal "The new credit lasts until #{Copy.day_year(batch.expires_on)}.", Push::Words.for(told("package_renewed").sole).body[/The new credit.*/]
        travel_to t("2027-01-04 09:00")
        assert_match(/ It last renewed on \w+ \d+ Dec 2026 for S\$955\./, on_home.renewals.sole.line)
      end
    end

    # The coach never sent it, so the list says who did and who it is for.
    test "a link made because the package didn't renew has her name on the coach's list, as sent by HiCoach" do
      with_payments do |fake|
        buy(fake)
        fake.decline_with = "issuer_declined"
        book(3, 3, 3, 1)
        listed = -> { Coach::PackageLinks.new(daniel, now: Time.current).call }
        day = Copy.day(Time.current)
        link = listed.call.find { _1[:status] == "waiting" }
        assert_equal [ sarah.name, "Sent by HiCoach #{day} · not bought yet" ], link.values_at(:student, :line)
        travel_to t("2027-01-04 09:00")
        assert_equal "Sent by HiCoach #{day} 2026 · not bought yet", listed.call.find { _1[:status] == "waiting" }[:line]
        assert_match(/\ABought \w+ \d+ Dec 2026 for S\$955\z/, listed.call.find { _1[:status] == "bought" }[:line])
      end
    end

    { "the coach's" => -> { daniel.user }, "her" => -> { sarah } }.each do |whose, user|
      test "while #{whose} account is switched off nothing renews, and nobody is told that it will" do
        with_payments do |fake|
          buy(fake)
          instance_exec(&user).update_columns(switched_off_at: Time.current)
          book(3, 3, 3)
          PackageCreditsJob.perform_now
          book(1)
          assert_empty fake.captured
          assert_empty Notification.where(user: sarah).where("kind LIKE 'package_renew%'")
        end
      end
    end

    test "Home leads to the payment her bank wants to approve, until the package is bought" do
      with_payments do |fake|
        buy(fake)
        fake.needs_action = true
        travel 1.minute
        book(3, 3, 3, 1)
        stopped = on_home.not_renewed.sole
        assert_equal [ "Approve the payment", URI(told("package_renewal_needs_approval").sole.data["link_url"]).path ], [ stopped.button, stopped.path ]
        assert_match(/bank/, stopped.line)

        fake.needs_action = false
        travel 1.minute
        Buy.new(PackageLink.find_by_code(stopped.path.split("/").last), sarah, now: Time.current).call
        assert_empty on_home.not_renewed
      end
    end

    def on_home = Student::Home.new(sarah, now: Time.current).coaches.find { _1.name == daniel.user.name }

    # Joshua, 11 Dec 2026: a request waiting for Daniel doesn't renew the package until he accepts it.
    def request_last_hour
      day = t("2026-12-17 09:00")
      perform_enqueued_jobs(only: RenewPackageJob) do
        create_request(learner: :sarah_koh, starts_at: day, ends_at: day + 1.hour, created_at: now)
      end
    end

    test "a request for her last hour renews the package only once Daniel accepts it" do
      with_payments do |fake|
        first = buy(fake)
        book(3, 3, 3)
        request = request_last_hour
        assert_equal 0, first.credit_batch.reload.left_minutes
        assert_nil first.reload.renewal
        assert_empty fake.captured

        perform_enqueued_jobs(only: RenewPackageJob) { ::Requests::AcceptBooking.new(daniel, request, now: now).call }
        assert_equal "paid", first.reload.renewal.status
        assert_equal [ 95_500 ], fake.captured.map(&:last)
      end
    end

    test "a request for her last hour that Daniel declines buys nothing, and the hour comes back" do
      with_payments do |fake|
        first = buy(fake)
        book(3, 3, 3)
        request = request_last_hour

        perform_enqueued_jobs(only: RenewPackageJob) { ::Requests::DeclineBooking.new(daniel, request, now: now).call }
        Renew.sweep(now: now)
        assert_nil first.reload.renewal
        assert_empty fake.captured
        assert_equal 60, first.credit_batch.reload.left_minutes
      end
    end

    test "unchecked when she bought it, it never renews" do
      with_payments do |fake|
        buy(fake, auto_renew: false)
        book(3, 3, 3, 1)
        assert_empty fake.captured
        assert_empty told("package_renews_soon")
        assert_equal 1, credit.count
      end
    end

    test "a price rise asks her first, with a link to buy it at the new price" do
      with_payments do |fake|
        first = buy(fake)
        @package.update!(price_cents: 99_000)
        book(3, 3, 3, 1)

        assert_empty fake.captured
        stopped = told("package_renewal_stopped").sole
        assert_equal [ "price_changed", 99_000 ], stopped.data.values_at("reason", "price_cents")
        link = PackageLink.where(payer: sarah).order(:created_at).last
        assert_equal link.url, stopped.data["link_url"]
        assert_nil first.reload.renewal
      end
    end

    test "a lower price is simply charged" do
      with_payments do |fake|
        buy(fake)
        @package.update!(price_cents: 90_000)
        book(3, 3, 3, 1)
        assert_equal [ 90_000 ], fake.captured.map(&:last)
      end
    end

    test "a package the coach paused doesn't renew, and she is told" do
      with_payments do |fake|
        buy(fake)
        @package.update!(status: "paused")
        book(3, 3, 3, 1)

        assert_empty fake.captured
        assert_equal [ [ "package_paused", nil ] ], told("package_renewal_stopped").map { _1.data.values_at("reason", "link_url") }
        # No notice while it is paused: it won't renew.
        assert_empty told("package_renews_soon")
      end
    end

    test "with no saved card any more it doesn't renew" do
      with_payments do |fake|
        buy(fake)
        sarah.payment_cards.each { _1.update!(expiry_year: 2025) }
        book(3, 3, 3, 1)
        assert_empty fake.captured
        assert_equal [ "no_card" ], told("package_renews_soon").map { _1.data["reason"] }
        assert_equal [ "no_card" ], told("package_renewal_stopped").map { _1.data["reason"] }
      end
    end

    test "a declined card buys nothing, turns auto-renew off and emails her a link to buy it again" do
      with_payments do |fake|
        first = buy(fake)
        fake.decline_with = "insufficient_funds"
        book(3, 3, 3, 1)
        assert_emails(1) { perform_enqueued_jobs }

        assert_empty fake.captured
        assert_not first.reload.auto_renew
        # It can't be turned on again ("Your packages" no longer lists it): it is bought again through the link.
        assert_not Packages::Renew.switchable?(first, now: Time.current)
        assert_equal [ "failed", "insufficient_funds" ], first.renewal.attributes.values_at("status", "failure_code")
        declined = told("package_renewal_declined").sole
        assert_equal PackageLink.where(payer: sarah).order(:created_at).last.url, declined.data["link_url"]
        mail = ActionMailer::Base.deliveries.last
        assert_equal "Your package with Daniel didn't renew", mail.subject
        assert_equal 1, credit.count
      end
    end

    # Sarah saves another card while the bank says no to the first. says: what Airwallex answers for each card.
    def replaced_meanwhile(fake, first:, second: nil)
      asked, confirm = [], fake.method(:confirm_hold)
      new_card = nil
      answers = lambda do |id, consent_id:, **options|
        asked << consent_id
        if asked.one?
          sarah.payment_cards.active.update_all(status: "replaced", replaced_at: Time.current)
          new_card = give_card(sarah)
          first.call
        else
          raise second if second.is_a?(Exception)

          second || confirm.call(id, consent_id: consent_id, **options)
        end
      end
      fake.stub(:confirm_hold, answers) { book(3, 3, 3, 1) }
      [ asked, new_card ]
    end

    def no(code = "issuer_declined") = Payments::Hold.new(status: "declined", failure_code: code)

    { "the bank says no" => -> { Payments::Hold.new(status: "declined", failure_code: "issuer_declined") },
      "its permission has ended" => -> { raise Payments::Unavailable.new("consent is disabled", code: "resource_disabled", status: 400) } }.each do |what, first|
      test "she replaces her card as the package renews, and for the old one #{what}: the new one pays, once, and renewing stays on" do
        with_payments do |fake|
          bought = buy(fake)
          asked, new_card = replaced_meanwhile(fake, first: first)
          assert_equal [ 2, new_card.consent_id ], [ asked.size, asked.last ]
          renewal = bought.reload.renewal
          assert_equal [ "paid", true ], renewal.attributes.values_at("status", "auto_renew")
          assert_equal [ [ renewal.intent_id, 95_500 ] ], fake.captured.last(1)
          assert_equal 1, fake.captured.count { |id, _| id == renewal.intent_id }
          assert_empty told("package_renewal_declined")
        end
      end
    end

    test "she replaces her card as the package renews, and for the old one the bank wants her approval: the new one isn't asked" do
      with_payments do |fake|
        bought = buy(fake)
        asked, = replaced_meanwhile(fake, first: -> { Payments::Hold.new(status: "needs_action", failure_code: nil) })
        assert_equal 1, asked.size
        assert_equal [ "failed", "needs_approval" ], bought.reload.renewal.attributes.values_at("status", "failure_code")
        assert_equal [ 1, 0 ], [ told("package_renewal_needs_approval").count, fake.captured.size ]
      end
    end

    test "the bank says no and the payment goes through all the same: it is paid once, and she isn't told it was declined" do
      with_payments do |fake|
        bought = buy(fake)
        ask = fake.method(:confirm_hold)
        fake.stub(:confirm_hold, ->(*args, **options) { ask.call(*args, **options) && no }) { book(3, 3, 3, 1) }
        assert_equal [ "paid", true ], [ bought.reload.renewal.status, bought.auto_renew ]
        assert_equal [ [ bought.renewal.intent_id, 95_500 ] ], fake.captured
        assert_empty told("package_renewal_declined")
      end
    end

    test "credit from a renewal is on its way to a lesson in the package's own sport only" do
      with_payments do |fake|
        buy(fake)
        create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-14 08:00"), ends_at: t("2026-12-14 18:00"))
        coming = [ sports(:tennis), Sport.where.not(id: sports(:tennis).id).first ].map do |sport|
          Renew.coming_for?(Lesson.new(payer: sarah, coach_profile: daniel, sport: sport), now: now)
        end
        assert_equal [ true, false ], coming.map { _1 ? true : false }
      end
    end

    test "the new card is declined too: no third try, and she is told as for any declined card" do
      with_payments do |fake|
        bought = buy(fake)
        before = fake.captured.size
        asked, = replaced_meanwhile(fake, first: -> { no }, second: no("insufficient_funds"))
        assert_equal 2, asked.size
        assert_equal [ "failed", "insufficient_funds" ], bought.reload.renewal.attributes.values_at("status", "failure_code")
        assert_equal [ false, 1, before ], [ bought.auto_renew, told("package_renewal_declined").count, fake.captured.size ]
        Packages::Renew.sweep(now: 1.hour.from_now)
        assert_equal 1, PackagePurchase.where(renewed_from: bought).count
      end
    end

    test "Airwallex won't take the new card on that payment: she is told as for any declined card" do
      with_payments do |fake|
        bought = buy(fake)
        replaced_meanwhile(fake, first: -> { no }, second: Payments::Unavailable.new("no", code: "invalid_status_for_operation", status: 400))
        assert_equal [ "failed", "issuer_declined" ], bought.reload.renewal.attributes.values_at("status", "failure_code")
        assert_equal 1, told("package_renewal_declined").count
      end
    end

    test "a card that isn't replaced is asked once" do
      with_payments do |fake|
        buy(fake)
        asked = []
        fake.stub(:confirm_hold, ->(_id, consent_id:, **) { asked << consent_id and no }) { book(3, 3, 3, 1) }
        assert_equal 1, asked.size
        assert_equal 1, told("package_renewal_declined").count
      end
    end

    test "a bank that wants her to approve it takes nothing yet and emails her a link to approve it" do
      with_payments do |fake|
        first = buy(fake)
        fake.needs_action = true
        book(3, 3, 3, 1)
        assert_emails(1) { perform_enqueued_jobs }

        assert_equal [ first.reload.renewal.intent_id ], fake.released
        assert_empty fake.captured
        assert_empty told("package_renewal_declined")
        approve = told("package_renewal_needs_approval").sole
        link = PackageLink.where(payer: sarah).order(:created_at).last
        assert_equal [ 95_500, link.url ], approve.data.values_at("price_cents", "link_url")
        assert_equal "Approve the payment to renew your package with Daniel", ActionMailer::Base.deliveries.last.subject

        # On the link she pays, her bank approves, and the package she buys renews in turn.
        fake.needs_action = false
        assert Buy.new(link, sarah, now: Time.current).call.auto_renew
      end
    end

    test "her card declines or her bank wants to approve it, and Airwallex then can't cancel the payment: she is told all the same" do
      with_payments do |fake|
        first = buy(fake)
        fake.decline_with = "insufficient_funds"
        cancel = fake.method(:release)
        fake.define_singleton_method(:release) { |_id| raise Payments::Unavailable, "timed out" }
        book(3, 3, 3, 1)
        assert_emails(1) { perform_enqueued_jobs }
        assert_equal 1, told("package_renewal_declined").count
        assert_not first.reload.auto_renew
        assert_equal "starting", first.renewal.status

        # The payment is given up by the hourly check once Airwallex answers, and takes nothing.
        fake.define_singleton_method(:release) { |id| cancel.call(id) }
        Buy.sweep(now: Time.current + 3.days)
        assert_equal [ "failed", [] ], [ first.renewal.reload.status, fake.captured ]
        assert_equal 1, told("package_renewal_declined").count
      end
    end

    test "when Airwallex can't be reached nothing is bought, and the hourly job tries again" do
      with_payments do |fake|
        first = buy(fake)
        fake.down = true
        book(3, 3, 3, 1)
        assert_nil first.reload.renewed_at

        fake.down = false
        travel 1.hour
        Renew.sweep(now: Time.current)
        assert_equal "paid", first.reload.renewal.status
      end
    end

    # The hourly job opens only the packages in their last hour. Whatever it leaves alone has nothing to tell or to buy.
    test "the hourly job finds every package in its last hour of credit, and leaves out none that has something to do" do
      with_payments do |fake|
        today = Date.new(2026, 12, 12)
        taught = (1..6).map { |n| create_confirmed(learner: :sarah_koh, starts_at: now - n.days, ends_at: now - n.days + 1.hour, status: "completed") }
        left = { full: {}, over: { minutes: 61 }, last: { minutes: 60 }, today: { minutes: 45, expires_on: today },
                 expired: { minutes: 45, expires_on: today - 1 }, paid_back: { minutes: 600, paid_back_minutes: 540 },
                 used: { minutes: 180 }, came_back: { minutes: 180 }, used_up: { minutes: 120 } }
        bought = left.transform_values { buy(fake).tap { |one| one.update!(paid_at: now - 1.hour) } }
        left.each { |name, credit| bought[name].credit_batch.update!(credit) }
        { used: %w[used reserved], came_back: %w[used returned], used_up: %w[used used] }.each do |name, statuses|
          statuses.each { CreditUse.create!(credit_batch: bought[name].credit_batch, lesson: taught.shift, minutes: 60, status: _1) }
        end

        Renew.sweep(now: now)
        assert_equal bought.values_at(:last, :today, :paid_back, :used).map(&:id).sort, told("package_renews_soon").map { _1.data["purchase_id"] }.sort
        assert_equal bought[:used_up], PackagePurchase.where.not(renewed_from_id: nil).sole.renewed_from
        assert_equal [ 95_500 ], fake.captured.map(&:last)

        # As the job did before: every package that renews, one by one.
        assert_no_difference [ -> { Notification.count }, -> { PackagePurchase.count }, -> { fake.captured.size } ] do
          PackagePurchase.paid.where(auto_renew: true, renewed_at: nil).find_each { Renew.new(_1, now: now).call }
        end
      end
    end

    test "a student who owes is still renewed, and the new credit pays off her unpaid lessons with Daniel" do
      with_payments do |fake|
        first = buy(fake)
        ended = ->(day, **more) do
          lesson = create_confirmed(learner: :sarah_koh, starts_at: t("#{day} 09:00"), ends_at: t("#{day} 10:00"), status: "completed", **more)
          Payments::Unpaid.record(lesson, nil, now: lesson.ends_at)
          lesson
        end
        plain = ended.("2026-12-08")
        far = ended.("2026-12-09", surcharge_cents: 1_500)
        with_mei = ended.("2026-12-10", coach_profile: coach_profiles(:mei))

        book(3, 3, 3, 1)
        renewal = first.reload.renewal
        assert_equal "paid", renewal.status

        # Paid with the new credit, as if it had been there: the coach earns at the package's rate.
        # The record of what she owed is kept, marked paid with credit.
        paid = plain.reload.unpaid_charge
        assert_equal [ UnpaidCharge::CREDIT, Time.current ], [ paid.paid_to, paid.paid_at ]
        assert_equal 60, plain.reserved_credit_minutes
        assert_equal [ renewal.hour_cents ], CoachEarning.where(lesson: plain, source: "package_credit_used").pluck(:amount_cents)
        # The distance charge is still owed by card; the other coach's lesson isn't touched.
        assert_equal far.fee.charge_cents(1_500), far.reload.unpaid_charge.amount_cents
        assert_equal 8_000, with_mei.reload.unpaid_charge.amount_cents
        assert UnpaidCharge.owing_by?(sarah)

        assert_equal 480, renewal.credit_batch.left_minutes
        renewed = told("package_renewed").sole
        assert_equal [ [ plain.starts_at.iso8601, 60 ], [ far.starts_at.iso8601, 60 ] ],
                     renewed.data["paid_lessons"].map { _1.values_at("starts_at", "minutes") }
        assert_equal 480, renewed.data["minutes_left"]
      end
    end

    # Spec, "Charging and credits", 6 (Joshua, 12 Dec 2026): credit that arrives is reserved for the
    # lessons already booked, and counts for auto-renew as if they had been booked after it.
    # Lisa has Chloe's weekly lesson, Mondays 4:00 pm, on her card: four weeks are booked. She buys
    # 5 hours for S$375 with "Renew automatically" checked.
    test "a package bought for four weekly lessons already booked: told it renews soon, and renewed when the fifth week is booked" do
      lisa = users(:lisa)
      give_card(lisa)
      weekly = RecurringSeries.create!(coach_profile: daniel, sport: sports(:tennis), learner: learners(:chloe), payer: lisa, weekday: 1,
                                       start_minute: 960, duration_minutes: 60, starts_on: Date.new(2026, 12, 14), rate_cents: 8000,
                                       status: "active")
      booked = Series::Extend.new(weekly, now: now).call
      assert_equal [ "Mon 14 Dec", "Mon 21 Dec", "Mon 28 Dec", "Mon 4 Jan" ], booked.map { Copy.day(_1.starts_at) }
      five_hours = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 5, price_cents: 37_500)
      lisas = -> { CreditBatch.where(payer: lisa, source: "package").order(:added_at, :id) }
      told = ->(kind) { Notification.where(user: lisa, kind: kind).map { _1.data["price_cents"] } }

      with_payments do |fake|
        first = perform_enqueued_jobs(only: RenewPackageJob) do
          Buy.new(PackageLink.create!(coach_profile: daniel, package: five_hours), lisa, now: now, auto_renew: true).call
        end

        # S$375 once. The four lessons take 4 hours, 1 hour is left, and she is told it will renew.
        assert_equal [ 37_500 ], fake.captured.map(&:last)
        assert_equal [ 60, 60, 60, 60 ], booked.map { _1.reload.reserved_credit_minutes }
        assert_equal [ 60 ], lisas.call.map(&:left_minutes)
        assert_equal [ [ 37_500 ], [] ], [ told.("package_renews_soon"), told.("package_renewed") ]
        Renew.sweep(now: Time.current)
        assert_nil first.reload.renewal

        # A week on, the fifth Monday is booked (weekly lessons are made 4 weeks ahead). It takes the
        # last hour, so the package is bought again: S$375 more, S$750 in all, and 5 hours are left.
        travel_to t("2026-12-19 08:45")
        fifth = perform_enqueued_jobs(only: RenewPackageJob) { Series::Extend.new(weekly, now: Time.current).call }
        assert_equal [ [ "Mon 11 Jan" ], [ 60 ] ], [ fifth.map { Copy.day(_1.starts_at) }, fifth.map { _1.reload.reserved_credit_minutes } ]
        assert_equal [ 37_500, 37_500 ], fake.captured.map(&:last)
        assert_equal [ "paid", 37_500 ], [ first.reload.renewal.status, first.renewal.charged_cents ]
        assert_equal [ 0, 300 ], lisas.call.map(&:left_minutes)
        assert_equal [ [ 37_500 ], [ 37_500 ] ], [ told.("package_renews_soon"), told.("package_renewed") ]
        assert_equal 300, Notification.find_by!(user: lisa, kind: "package_renewed").data["minutes_left"]

        Renew.sweep(now: Time.current)
        assert_equal 2, fake.captured.size
      end
    end

    # Sarah's package is 2 hours for S$150. She owes for a lesson that ended, and has a 4-hour lesson
    # booked that her 2 hours pay half of.
    test "a renewal pays what she owes first, then her booked lessons, and renews again only while a package is all taken" do
      @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 2, price_cents: 15_000)
      with_payments do |fake|
        first = buy(fake)
        owed = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-08 09:00"), ends_at: t("2026-12-08 10:00"), status: "completed")
        Payments::Unpaid.record(owed, nil, now: owed.ends_at)

        book(4)
        long = Lesson.find_by!(payer: sarah, starts_at: t("2026-12-14 09:00"))
        second = first.reload.renewal
        third = second.renewal

        # The second package: the hour she owed, then an hour of the booked lesson. (Both are written at
        # the same frozen moment, so the order asked for is by status, not by time.)
        assert_equal [ [ owed.id, 60, "used" ], [ long.id, 60, "reserved" ] ],
                     second.credit_batch.credit_uses.order(status: :desc).pluck(:lesson_id, :minutes, :status)
        assert_equal UnpaidCharge::CREDIT, owed.reload.unpaid_charge.paid_to
        # It is all taken, so it renews in turn; the third gives the lesson its last hour and keeps one.
        assert_equal [ 240, 0 ], [ long.reload.reserved_credit_minutes, Lessons::Payment.new(long, now: Time.current).card_cents ]
        assert_equal [ 0, 0, 60 ], [ first, second, third ].map { _1.credit_batch.reload.left_minutes }
        assert_nil third.renewal
        # 5 hours were needed and 6 bought: S$150 twice after the first.
        assert_equal [ 15_000, 15_000 ], fake.captured.map(&:last)
        assert_equal 0, told("package_renewed").find { _1.data["purchase_id"] == second.id }.data["minutes_left"]
      end
    end

    test "a lesson HiCoach has already paid Daniel for isn't paid again from the new credit" do
      with_payments do |fake|
        first = buy(fake)
        lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-08 09:00"), ends_at: t("2026-12-08 10:00"), status: "completed")
        owed = Payments::Unpaid.record(lesson, nil, now: lesson.ends_at)
        lisa = users(:lisa)
        StaffMember.create!(email: "lisa@hicoach.app", user: lisa, approves_payouts: true)
        Payments::Unpaid.cover(owed, by: lisa, now: now)

        book(3, 3, 3, 1)
        renewal = first.reload.renewal
        assert_equal "paid", renewal.status
        assert_not owed.reload.paid?
        assert_equal 0, lesson.reload.reserved_credit_minutes
        assert_empty CoachEarning.where(lesson: lesson, source: "package_credit_used")
        assert_equal 600, renewal.credit_batch.left_minutes
        assert_empty told("package_renewed").sole.data["paid_lessons"]
      end
    end

    test "with payments off the credit is given again without paying" do
      Buy.new(PackageLink.create!(coach_profile: daniel, package: @package), sarah, now: now).call
      book(3, 3, 3, 1)
      assert_equal [ 600, 600 ], credit.map(&:minutes)
    end

    # Sarah owes for an hour that ended and for one with a S$15 distance charge, which credit never pays.
    def owed_for(day, **more)
      lesson = create_confirmed(learner: :sarah_koh, starts_at: t("#{day} 09:00"), ends_at: t("#{day} 10:00"), status: "completed", **more)
      Payments::Unpaid.record(lesson, nil, now: lesson.ends_at)
      lesson
    end

    # The package's page takes nothing while she owes (package_owed), so nothing may tell her to buy it again there.
    test "while she owes something, every place that offers the package again says what is owed and leads to Your card" do
      with_payments do |fake|
        purchase = buy(fake)
        link = PackageLink.create!(coach_profile: daniel, package: @package, payer: sarah)
        tell = lambda do
          travel 1.minute
          kinds = %w[price_changed no_card not_finished].map { [ "package_renewal_stopped", { reason: _1 } ] } +
                  [ [ Buy::LET_GO_KIND, {} ], [ "package_renewal_declined", {} ], [ "package_renewal_needs_approval", {} ] ]
          kinds.map do |kind, more|
            Notify.record(user: sarah, kind: kind, data: { purchase_id: purchase.id, coach_name: daniel.user.name, hours: 10, sport_name: "Tennis",
                                                           price_cents: 95_500, link_url: link.url }.merge(more))
            Notification.where(user: sarah, kind: kind).order(:created_at, :id).to_a.find { !@seen&.include?(_1.id) }.tap { (@seen ||= []) << _1.id }
          end
        end
        offers = /buy it again|Open the package, pay/
        owed = "You have S$366.04 to pay before you can buy a package: see Your card."
        home = -> { on_home.not_renewed.map { [ _1.line, _1.button, _1.path ] } }

        first = tell.call.map { Push::Words.for(_1) }
        first.each { assert_match offers, _1.body }
        assert_equal [ "/my/package-links/#{link.display_code}" ], first.map(&:address).uniq
        home.call.each { |line, _, path| assert_match offers, line; assert_equal "/p/#{link.display_code}", path }

        charge = UnpaidCharge.create!(package_purchase: purchase, payer: sarah, amount_cents: 36_604, reason: "package_disputed")
        # Home says how it is now, also of what she was told before.
        home.call.each do |line, button, path|
          assert_no_match offers, line
          assert_equal [ true, "See what's owed", "/account/card" ], [ line.end_with?(" #{owed}"), button, path ]
        end
        notices = tell.call
        notices.map { Push::Words.for(_1) }.each do |words|
          assert_no_match offers, words.body
          assert_equal [ true, WebAddress.url("account/card") ], [ words.body.end_with?(" #{owed}"), words.address ]
        end
        notices.last(2).each do |notice|
          email = Emails::Urgent.message(notice)
          assert_equal [ "Your package with Daniel didn't renew", owed, "See what's owed", WebAddress.url("account/card") ],
                       [ email.subject, email.lines.last, email.button, email.url ]
        end

        charge.update!(paid_at: Time.current, paid_to: "hicoach")
        home.call.each { |line, _, path| assert_match offers, line; assert_equal "/p/#{link.display_code}", path }
      end
    end

    test "an unpaid lesson whose late card payment is already held is left to the card, and paying owed lessons twice pays once" do
      with_payments do |fake|
        first = buy(fake)
        held = owed_for("2026-12-08")
        Payments::PlaceHold.new(held, now: now).call
        plain = owed_for("2026-12-09")

        paid = PayOwed.call(first, now: now)
        assert_equal [ plain.starts_at.iso8601 ], paid.pluck("starts_at")
        assert_not held.reload.unpaid_charge.paid?
        assert_equal [ 0, [ "held" ] ], [ held.reserved_credit_minutes, held.card_payments.pluck(:status) ]

        assert_empty PayOwed.call(first, now: now)
        assert_equal 1, CoachEarning.where(lesson: plain).count
        assert_equal 540, first.credit_batch.reload.left_minutes
        assert_equal 540, plain.reload.credit_left_minutes, "what the lesson says is left: 9 hours"

        # The card pays the held one, as CardChargesJob does within 5 minutes.
        CardChargesJob.perform_now
        assert_equal [ [ "lesson_charge", 7612 ] ], CoachEarning.where(lesson: held).pluck(:source, :amount_cents)
        assert_equal [ true, nil ], held.reload.unpaid_charge.then { [ _1.paid?, _1.paid_to ] }
      end
    end

    test "new credit pays only what its buyer owes, never another student's lesson with the same coach" do
      with_payments do |fake|
        first = buy(fake)
        sarahs = owed_for("2026-12-08")
        marcus = create_confirmed(learner: :marcus, starts_at: t("2026-12-09 09:00"), ends_at: t("2026-12-09 10:00"), status: "completed")
        Payments::Unpaid.record(marcus, nil, now: marcus.ends_at)

        assert_equal [ sarahs.starts_at.iso8601 ], PayOwed.call(first, now: now).pluck("starts_at")
        assert_equal [ false, 0 ], [ marcus.reload.unpaid_charge.paid?, marcus.reserved_credit_minutes ]
        assert_equal 540, first.credit_batch.reload.left_minutes
      end
    end

    test "a lesson partly paid with older credit takes only the rest of its hour from the new credit" do
      with_payments do |fake|
        first = buy(fake)
        lesson = owed_for("2026-12-08", reserved_credit_minutes: 30)
        assert_equal 4000, lesson.unpaid_charge.amount_cents, "half of S$80"

        assert_equal [ 30 ], PayOwed.call(first, now: now).pluck("minutes")
        assert_equal [ true, 60, 570 ], [ lesson.reload.unpaid_charge.paid?, lesson.reserved_credit_minutes, first.credit_batch.reload.left_minutes ]
      end
    end

    test "a payment her bank still waits to approve is let go once credit has paid the lesson, so approving it takes nothing" do
      with_payments do |fake|
        first = buy(fake)
        lesson = owed_for("2026-12-08")
        fake.needs_action = true
        Payments::PlaceHold.new(lesson, now: now).call
        payment = lesson.card_payments.sole
        assert_equal "needs_action", payment.status

        assert_equal [ 60 ], PayOwed.call(first, now: now).pluck("minutes")
        assert_equal "released", payment.reload.status
        CardChargesJob.perform_now
        assert_empty fake.captured
        assert_equal [ "package_credit_used" ], CoachEarning.where(lesson: lesson).pluck(:source)
      end
    end

    # What HiCoach has paid the coach for the lesson's promo code, less what came off again.
    def hicoach_paid(lesson) = CoachEarning.where(lesson: lesson, source: %w[promo_code promo_code_returned]).sum(:amount_cents)

    # Spec, "Lesson packages" and "Promo codes", rule 3: the lesson is paid as if the credit had been there when it
    # ended, so HiCoach's part for its code, in the wallet since then, comes down to what the card's part leaves of it.
    test "credit that pays an unpaid lesson with HiCoach's code takes HiCoach's part back off the coach" do
      with_payments do |fake|
        first = buy(fake)
        code = PromoCode.create!(code: "SUMMER", percent_off: 50)
        first.credit_batch.update!(expires_on: now.to_date - 1)
        whole = owed_for("2026-12-07", promo_code: code)
        far = owed_for("2026-12-08", promo_code: code, surcharge_cents: 1_000)
        late = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-09 09:00"), ends_at: t("2026-12-09 10:00"), promo_code: code)
        Cancellation.create!(lesson: late, reason: "student", inside_window: true, cancelled_by: sarah, cancelled_at: t("2026-12-09 08:00"))
        late.update!(status: "cancelled")
        Payments::Unpaid.record(late, nil, now: t("2026-12-09 10:00"))
        half = owed_for("2026-12-10", promo_code: code)
        # Enough for three of them and half of the last.
        first.credit_batch.update!(minutes: 210, expires_on: now.to_date + 90)
        lessons = [ whole, far, late, half ]
        assert_equal [ 3_856 ] * 4, lessons.map { hicoach_paid(_1) }

        2.times { PayOwed.call(first, now: now) }

        hour = first.hour_cents
        assert_equal [ [ hour, 0 ], [ hour, 0 ], [ hour, 0 ], [ hour / 2, 3_856 - 1_928 ] ],
                     lessons.map { |lesson| [ CoachEarning.where(lesson: lesson, source: "package_credit_used").sum(:amount_cents), hicoach_paid(lesson) ] }
        assert_equal [ nil, 1_000, nil, 2_000 ], lessons.map { |lesson| lesson.reload.unpaid_charge.then { _1.amount_cents unless _1.paid? } }
        # What was paid out with the lesson is never rewritten: the difference has its own row.
        assert_equal [ [ "package_credit_used", hour ], [ "promo_code", 3_856 ], [ "promo_code_returned", -3_856 ] ],
                     CoachEarning.where(lesson: whole).order(:source).pluck(:source, :amount_cents)
        wallet = Coach::Wallet.new(whole.coach_profile, now: now).call
        assert_includes wallet[:earnings].pluck(:title), "Taken back for SUMMER, credit paid the lesson, Sarah Koh"
        assert_includes Admin::LessonMoney.new(whole).lines.map(&:label), "Taken back from the coach for the promo code: credit paid the lesson"
        assert_match "S$20 off. HiCoach paid you S$19.28 for it.", Coach::LessonDetailLines.promo_note(Lessons::Payment.new(half, now: now))
      end
    end

    # A package at S$12 an hour brings less than HiCoach's part did, and the wallet is already withdrawn.
    test "what comes off HiCoach's part is taken from a withdrawal that isn't sent yet when the wallet has too little" do
      with_payments do |fake|
        first = buy(fake)
        first.update!(charged_cents: 12_000)
        coach = first.coach_profile
        CoachEarning.where(coach_profile: coach).delete_all
        coach.withdrawals.destroy_all
        lesson = owed_for("2026-12-08", promo_code: PromoCode.create!(code: "NEARLY", percent_off: 99), surcharge_cents: 1_000)
        # The S$90 with the trip would bring S$85.76; the S$10.80 the card owes brings S$9.41.
        assert_equal 7_635, hicoach_paid(lesson)
        withdrawal = coach.withdrawals.create!(amount_cents: 7_635, status: "requested", requested_at: now, paid_on: now.to_date + 7)

        PayOwed.call(first, now: now)

        assert_equal [ 0, first.hour_cents ], [ Coach::Wallet.available_cents(coach, now), withdrawal.reload.amount_cents ]
        # No payment went back to anyone, so the wallet doesn't say one did.
        shown = -> { Coach::Wallet.new(coach, now: now).call }
        assert_match(/, less S\$65\.34 for HiCoach's part of a promo code\z/, shown.call[:withdrawals].sole[:line])
        CoachEarning.create!(coach_profile: coach, source: "refund", amount_cents: -8_000, earned_at: now)
        assert_equal "You owe S$80 for a payment a student gets back and HiCoach's part of a promo code. " \
                     "It comes off your next earnings, and you can withdraw again once it's cleared.", shown.call[:owed_line]
        assert_match(/, less S\$65\.34 for a payment a student gets back and HiCoach's part of a promo code\z/, shown.call[:withdrawals].sole[:line])
      end
    end

    test "credit paid the hour while Pay now was reading what she owed: the card takes the distance charge only" do
      with_payments do |fake|
        first = buy(fake)
        far = owed_for("2026-12-09", surcharge_cents: 1_500)
        # What Pay now has in hand, read before the credit came.
        stale = UnpaidCharge.includes(:lesson).find(far.unpaid_charge.id).tap(&:lesson)
        PayOwed.call(first, now: now)

        assert Payments::Unpaid.settle(stale, now: now).paid?
        assert_equal [ far.fee.charge_cents(1_500) ], fake.captured.map(&:last)
        assert_equal %w[lesson_charge package_credit_used], CoachEarning.where(lesson: far).order(:source).pluck(:source)
        assert_equal far.fee.coach_receives_cents(far.fee.charge_cents(1_500)), CoachEarning.find_by!(lesson: far, source: "lesson_charge").amount_cents
      end
    end
  end
end
