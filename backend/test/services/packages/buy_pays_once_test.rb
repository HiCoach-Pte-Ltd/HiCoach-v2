require "test_helper"

# A package payment is never taken twice, and never for more than the button said (spec, "Lesson packages",
# "A package payment is taken once"). For one link and one login, Airwallex is asked to take money at most once,
# for the amount the student was shown, and every payment taken ends as a paid purchase with its credit.
#
# Each test forces one order of events in one process: what Airwallex does by itself (the student's bank
# approves, an answer is lost) and what its message to HiCoach does (Payments::Webhook calls Buy.settle) are run
# at the moment the test names. Sat 12 Dec 2026, 8:45 am. Daniel's 10 hours of tennis cost S$955; his code SUMMER
# takes S$40 off. Sarah Koh buys.
module Packages
  class BuyPaysOnceTest < ActiveJob::TestCase
    def now = t("2026-12-12 08:45")
    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)
    def lisa = users(:lisa)

    setup do
      travel_to now
      CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
      @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
      @link = PackageLink.create!(coach_profile: daniel, package: @package)
      @code = PromoCode.create!(code: "SUMMER", coach_profile: daniel, packages: true, weekly_weeks: 1, amount_off_cents: 4000)
      give_card(sarah)
    end

    def buy(typed = nil, user: sarah, link: @link, **more) = Buy.new(link.reload, user, now: Time.current, promo_code: typed, **more)
    def tries(user = sarah) = PackagePurchase.where(payer: user).order(:created_at, :id)
    # Each try's status and why it failed (or, while it is still "starting", why it is being given up), in the order of the words (the tries are made in the same frozen second).
    def states = tries.pluck(:status, :failure_code).sort_by { _1.join(" ") }
    def credit(user = sarah) = CreditBatch.where(payer: user, coach_profile: daniel)
    def uses = @code.uses.counted.count
    def refused(code, &press) = assert_equal(code, assert_raises(Requests::Refused, &press).code)

    # Airwallex's message about a payment arrives: HiCoach reads the purchase afresh and asks Airwallex.
    def message_about(purchase) = Buy.settle(PackagePurchase.find(purchase.id), now: Time.current)

    # Runs the block once, straight after Airwallex has next answered what became of this payment: what
    # happens between HiCoach asking and HiCoach acting on the answer.
    def after_next_answer_about(fake, intent_id)
      ask = fake.method(:intent)
      waiting = true
      fake.define_singleton_method(:intent) do |id|
        answer = ask.call(id)
        if waiting && id == intent_id
          waiting = false
          yield
        end
        answer
      end
    end

    # Airwallex takes the money, and its answer never reaches HiCoach, the next `times` times it is asked to.
    def lose_capture_answers(fake, times: 1)
      take = fake.method(:capture)
      fake.define_singleton_method(:capture) do |id, cents|
        take.call(id, cents)
        raise Payments::Unavailable, "timed out" if (times -= 1) >= 0
      end
    end

    # besides: what was taken by hand in Airwallex's own pages (taken_by_hand), which HiCoach never asked for.
    def assert_bought_once(fake, purchase, cents: 95_500, besides: [])
      assert_equal [ [ purchase.intent_id, cents ] ], fake.captured - besides
      assert_empty fake.held, "a hold was left on the card"
      assert_equal [ "paid", cents ], [ purchase.reload.status, purchase.charged_cents ]
      assert_equal [ purchase ], tries.select(&:paid?)
      assert_equal [ purchase.id ], credit.map(&:package_purchase_id)
      assert_equal purchase, @link.reload.purchase
    end

    # --- Two tabs -----------------------------------------------------------------------------------------

    test "the bank's form approved in one tab, Pay pressed in another before Airwallex's message: the approved payment is taken, once" do
      with_payments do |fake|
        first = PackagePurchase.find_by!(intent_id: buy.start[:intent_id])
        fake.approve(first.intent_id)

        assert_equal first, buy(shown_cents: 95_500).call
        assert_bought_once(fake, first)
        assert_equal [ [ "paid", nil ] ], states
        assert_empty fake.released
        # The message, late, and another press: nothing more.
        message_about(first)
        assert_equal first, buy(shown_cents: 95_500).call
        assert_equal({ done: true }, buy.start)
        assert_bought_once(fake, first)
      end
    end

    test "Airwallex's message takes the money between the second tab asking about the first try and giving it up: the paid try stays paid" do
      with_payments do |fake|
        first = PackagePurchase.find_by!(intent_id: buy.start[:intent_id])
        # The second tab asks: not approved yet. Then the bank approves and the message lands, before the second
        # tab gets as far as giving the first try up.
        after_next_answer_about(fake, first.intent_id) do
          fake.approve(first.intent_id)
          message_about(first)
        end

        assert_equal first, buy.call
        assert_bought_once(fake, first)
        assert_equal [ [ "paid", nil ] ], states
        assert_empty fake.released
      end
    end

    test "the same, with the bank's form opened again in the second tab: it is told the package is bought" do
      with_payments do |fake|
        first = PackagePurchase.find_by!(intent_id: buy.start[:intent_id])
        after_next_answer_about(fake, first.intent_id) do
          fake.approve(first.intent_id)
          message_about(first)
        end

        assert_equal({ done: true }, buy.start)
        assert_bought_once(fake, first)
      end
    end

    test "the second tab gives the first try up before the bank approves it: its payment is cancelled, and a late message takes nothing" do
      with_payments do |fake|
        first = PackagePurchase.find_by!(intent_id: buy.start[:intent_id])
        second = PackagePurchase.find_by!(intent_id: buy.start[:intent_id])
        assert_equal [ %w[failed replaced], [ "starting", nil ] ], states
        # Cancelled at Airwallex before it was recorded as given up: nothing can be held on it any more.
        assert_equal [ first.intent_id ], fake.released
        assert_equal "CANCELLED", fake.intent(first.intent_id).status

        message_about(first)
        refused("payment_not_approved") { buy.finish(first.intent_id) }
        assert_empty fake.captured

        fake.approve(second.intent_id)
        assert_equal second, buy.finish(second.intent_id)
        assert_bought_once(fake, second)
      end
    end

    # --- An answer from Airwallex that never arrived --------------------------------------------------------

    test "the money is taken but the answer is lost, and the student presses Pay again: the first payment is the purchase, nothing is taken twice" do
      with_payments do |fake|
        lose_capture_answers(fake)
        refused("card_hold_unavailable") { buy.call }
        first = tries.sole
        assert_equal [ "starting", [ [ first.intent_id, 95_500 ] ] ], [ first.status, fake.captured ]
        assert_empty credit

        assert_equal first, buy.call
        assert_bought_once(fake, first)
        assert_equal [ [ "paid", nil ] ], states
        assert_equal 1, Notification.where(user: daniel.user, kind: "package_bought").count
      end
    end

    test "the money is taken but the answer is lost, and the student opens the bank's form through another link for the package: it says the package is bought" do
      with_payments do |fake|
        lose_capture_answers(fake)
        refused("card_hold_unavailable") { buy.call }
        first = tries.sole
        message_about(first)
        @link = PackageLink.create!(coach_profile: daniel, package: @package)

        assert_equal({ done: true }, buy.start)
        assert_bought_once(fake, first)
      end
    end

    test "the hold is placed but its answer is lost: pressing again takes that hold, not a second one" do
      with_payments do |fake|
        hold = fake.method(:confirm_hold)
        lost = true
        fake.define_singleton_method(:confirm_hold) do |*args, **more|
          answer = hold.call(*args, **more)
          raise Payments::Unavailable, "timed out" if lost

          answer
        end
        refused("card_hold_unavailable") { buy.call }
        first = tries.sole
        assert_equal [ [ first.intent_id, 95_500 ] ], fake.held
        lost = false

        assert_equal first, buy(shown_cents: 95_500).call
        assert_bought_once(fake, first)
      end
    end

    # The first press is held on the card at S$955 and Airwallex's answer is lost. Returns the try.
    def held_unheard(fake, **press)
      hold = fake.method(:confirm_hold)
      lost = true
      fake.define_singleton_method(:confirm_hold) do |*args, **more|
        answer = hold.call(*args, **more)
        raise Payments::Unavailable, "timed out" if lost && !(lost = false)

        answer
      end
      refused("card_hold_unavailable") { buy(**press).call }
      tries.sole
    end

    test "the price dropped after a hold nobody heard of: the next press takes the price its button showed, and lets the first hold go" do
      with_payments do |fake|
        first = held_unheard(fake, shown_cents: 95_500)
        @package.update!(price_cents: 90_000)

        second = buy(shown_cents: 90_000).call
        assert_bought_once(fake, second, cents: 90_000)
        assert_equal [ first.intent_id ], fake.released
        assert_equal [ %w[failed replaced], [ "paid", nil ] ], states
      end
    end

    test "a code applied after a hold nobody heard of: the next press takes the price after the code, not the held S$955" do
      with_payments do |fake|
        held_unheard(fake, shown_cents: 95_500)
        assert_bought_once(fake, buy("SUMMER", shown_cents: 91_500).call, cents: 91_500)
        assert_equal 1, uses
      end
    end

    test "an app that sends no price, after a hold nobody heard of: the hold is let go and today's price is taken" do
      with_payments do |fake|
        first = held_unheard(fake, shown_cents: 95_500)
        @package.update!(price_cents: 90_000)
        assert_bought_once(fake, buy.call, cents: 90_000)
        assert_equal [ first.intent_id ], fake.released
      end
    end

    test "how long the credit lasts changed after a hold nobody heard of: the next press buys what its page showed" do
      @package.update!(expiry_weeks: 4)
      with_payments do |fake|
        held_unheard(fake, shown_cents: 95_500)
        @package.update!(expiry_weeks: 52)

        assert_bought_once(fake, buy(shown_cents: 95_500).call)
        assert_equal Credits.today(now) + 52.weeks, credit.sole.expires_on
      end
    end

    test "lessons that make it renew at once were booked after a hold nobody heard of: the next press lets the hold go and buys nothing" do
      with_payments do |fake|
        shown = PackageLinks::Page.new(@link, sarah, now: now).shown
        first = held_unheard(fake, shown_cents: 95_500, shown: shown)
        5.times { |week| create_confirmed(learner: :sarah_koh, payer: sarah, starts_at: t("2027-01-04 10:00") + week.weeks, ends_at: t("2027-01-04 12:00") + week.weeks) }

        refused("shown_changed") { buy(shown_cents: 95_500, shown: shown).call }
        assert_equal [ [], [], [ first.intent_id ] ], [ fake.captured, fake.held, fake.released ]
      end
    end

    test "the same when that money was already taken: the package is bought, and renews for nothing the page didn't say" do
      with_payments do |fake|
        shown = PackageLinks::Page.new(@link, sarah, now: now).shown
        first = held_unheard(fake, shown_cents: 95_500, shown: shown)
        fake.capture(first.intent_id, 95_500)
        5.times { |week| create_confirmed(learner: :sarah_koh, payer: sarah, starts_at: t("2027-01-04 10:00") + week.weeks, ends_at: t("2027-01-04 12:00") + week.weeks) }

        perform_enqueued_jobs(only: RenewPackageJob) { assert_bought_once(fake, buy(shown_cents: 95_500, shown: shown).call) }
        assert_not first.reload.auto_renew
      end
    end

    test "the new price couldn't be asked for because the old hold couldn't be let go: the hourly check lets it go, and takes nothing" do
      with_payments do |fake|
        first = held_unheard(fake, shown_cents: 95_500)
        @package.update!(price_cents: 90_000)
        cancel = fake.method(:release)
        fake.define_singleton_method(:release) { |_id| raise Payments::Unavailable, "timed out" }
        refused("card_hold_unavailable") { buy(shown_cents: 90_000).call }
        fake.define_singleton_method(:release) { |id| cancel.call(id) }

        Buy.sweep(now: now + 1.hour)
        assert_equal [ [], [], [ %w[failed replaced] ] ], [ fake.captured, fake.held, states ]
        assert_bought_once(fake, buy(shown_cents: 90_000).call, cents: 90_000)
        assert_equal [ first.intent_id ], fake.released
      end
    end

    test "the bank's form is opened at a new price after a hold nobody heard of: the form asks for the new price" do
      with_payments do |fake|
        first = held_unheard(fake, shown_cents: 95_500)
        @package.update!(price_cents: 90_000)
        assert_equal 90_000, fake.intent(buy(shown_cents: 90_000).start[:intent_id]).amount_cents
        assert_equal [ [], [ first.intent_id ] ], [ fake.captured, fake.released ]
      end
    end

    test "money already taken for the earlier price is the purchase: it can't be let go, and nothing more is charged" do
      with_payments do |fake|
        lose_capture_answers(fake)
        refused("card_hold_unavailable") { buy(shown_cents: 95_500).call }
        first = tries.sole
        @package.update!(price_cents: 90_000)

        assert_equal first, buy(shown_cents: 90_000).call
        assert_bought_once(fake, first)
      end
    end

    test "Renew automatically is unticked on the second press: the earlier payment becomes the purchase, and it doesn't renew" do
      with_payments do |fake|
        lose_capture_answers(fake)
        refused("card_hold_unavailable") { buy(auto_renew: true).call }
        first = tries.sole
        assert first.auto_renew

        assert_equal first, buy(auto_renew: false).call
        assert_not first.reload.auto_renew
        # Sent again once it is bought, the click changes nothing: the switch is on "Your packages".
        buy(auto_renew: true).call
        assert_not first.reload.auto_renew
      end
    end

    test "Airwallex says it has no such payment: the try is given up and the student can buy" do
      with_payments do |fake|
        gone = PackagePurchase.find_by!(intent_id: buy.start[:intent_id])
        gone.update!(intent_id: "int_unknown")
        assert_bought_once(fake, buy.call)
        assert_equal [ "failed", "replaced" ], gone.reload.values_at(:status, :failure_code)
      end
    end

    test "a 404 that isn't Airwallex's word that there is no such payment, or that answers the taking: the try is kept and nothing more is charged" do
      with_payments do |fake|
        first = held_unheard(fake, shown_cents: 95_500)
        ask = fake.method(:intent)
        fake.define_singleton_method(:intent) { |_id| raise Payments::Unavailable.new("no page", status: 404) }
        refused("card_hold_unavailable") { buy(shown_cents: 95_500).call }
        fake.define_singleton_method(:intent) { |id| ask.call(id) }

        take = fake.method(:capture)
        fake.define_singleton_method(:capture) { |*_| raise Payments::Unavailable.new("gone", code: "resource_not_found", status: 404) }
        refused("card_hold_unavailable") { buy(shown_cents: 95_500).call }
        assert_equal [ "starting" ], tries.pluck(:status)
        fake.define_singleton_method(:capture) { |*args| take.call(*args) }

        assert_equal first, buy(shown_cents: 95_500).call
        assert_bought_once(fake, first)
      end
    end

    test "Airwallex can't be asked what became of the earlier try: the new press is refused, nothing is charged and the try is not given up" do
      with_payments do |fake|
        lose_capture_answers(fake)
        refused("card_hold_unavailable") { buy.call }
        first = tries.sole

        fake.down = true
        error = assert_raises(Requests::Refused) { buy.call }
        assert_equal [ "card_hold_unavailable", "Your card couldn't be checked right now. Try again in a minute." ], [ error.code, error.message ]
        assert_raises(Payments::Unavailable) { buy.start }
        assert_equal [ [ "starting", nil ] ], states
        assert_equal [ [ first.intent_id, 95_500 ] ], fake.captured

        # The hourly check finds the money taken and gives the credit.
        fake.down = false
        Buy.sweep(now: now + 1.hour)
        assert_bought_once(fake, first)
      end
    end

    test "the money is taken, its answer lost, between asking about the earlier try and giving it up: Airwallex won't cancel it, so nothing more is charged" do
      with_payments do |fake|
        first = PackagePurchase.find_by!(intent_id: buy.start[:intent_id])
        # Asked: not approved. Then the bank approves, the message's capture goes through at Airwallex and its
        # answer is lost, so HiCoach's record still says "starting".
        after_next_answer_about(fake, first.intent_id) do
          fake.approve(first.intent_id)
          lose_capture_answers(fake)
          assert_raises(Payments::Unavailable) { message_about(first) }
        end

        refused("card_hold_unavailable") { buy.call }
        assert_equal [ %w[starting replaced] ], states
        assert_equal [ [ first.intent_id, 95_500 ] ], fake.captured
        assert_empty fake.released

        assert_equal first, buy.call
        assert_bought_once(fake, first)
      end
    end

    test "a try is recorded as given up only once Airwallex has cancelled its payment" do
      with_payments do |fake|
        first = PackagePurchase.find_by!(intent_id: buy.start[:intent_id])
        cancel = fake.method(:release)
        fake.define_singleton_method(:release) { |_id| raise Payments::Unavailable, "timed out" }

        assert_raises(Payments::Unavailable) { buy.start }
        refused("card_hold_unavailable") { buy.call }
        assert_equal [ %w[starting replaced] ], states
        assert_empty fake.held

        fake.define_singleton_method(:release, cancel)
        second = buy.call
        assert_equal [ %w[failed replaced], [ "paid", nil ] ], states
        assert_bought_once(fake, second)
      end
    end

    test "the bank wants to approve a one-click payment and Airwallex then can't cancel it: the try stays open and the next press settles it first" do
      with_payments do |fake|
        fake.needs_action = true
        cancel = fake.method(:release)
        fake.define_singleton_method(:release) { |_id| raise Payments::Unavailable, "timed out" }
        refused("card_hold_unavailable") { buy.call }
        assert_equal [ %w[starting needs_approval] ], states

        fake.define_singleton_method(:release, cancel)
        refused("package_needs_approval") { buy.call }
        assert_equal [ %w[failed needs_approval], %w[failed replaced] ], states
        assert_equal tries.map(&:intent_id).sort, fake.released.sort
        assert_empty fake.captured
      end
    end

    # --- The hourly check ---------------------------------------------------------------------------------

    test "the hourly check gives a try up after 2 days, unless its payment was taken while it asked" do
      with_payments do |fake|
        first = PackagePurchase.find_by!(intent_id: buy.start[:intent_id])
        after_next_answer_about(fake, first.intent_id) do
          fake.approve(first.intent_id)
          message_about(first)
        end

        Buy.sweep(now: now + 49.hours)
        assert_bought_once(fake, first)
        assert_empty fake.released
      end
    end

    test "the answer to cancelling a try the bank wants to approve is lost: its code's use is kept for the bank's form" do
      with_payments do |fake|
        fake.needs_action = true
        cancel = fake.method(:release)
        lost = true
        fake.define_singleton_method(:release) do |id|
          cancel.call(id)
          raise Payments::Unavailable, "timed out" if lost
        end
        refused("card_hold_unavailable") { buy("SUMMER", shown_cents: 91_500).call }
        lost = false
        @code.update!(stopped_at: now)

        message_about(tries.sole)
        assert_equal [ [ %w[failed needs_approval] ], 1 ], [ states, uses ]
        assert_equal 91_500, fake.intent(buy("SUMMER", shown_cents: 91_500).start[:intent_id]).amount_cents
      end
    end

    test "one purchase that can't be settled is reported, and the hourly check goes on to the next" do
      five = Package.create!(coach_profile: daniel, sport: @package.sport, hours: 5, price_cents: 50_000)
      other = PackageLink.create!(coach_profile: daniel, package: five)
      with_payments do |fake|
        bad = PackagePurchase.find_by!(intent_id: buy.start[:intent_id])
        good = PackagePurchase.find_by!(intent_id: buy(link: other).start[:intent_id])
        [ bad, good ].each { fake.approve(_1.intent_id) }
        ask = fake.method(:intent)
        fake.define_singleton_method(:intent) { |id| id == bad.intent_id ? raise("something new") : ask.call(id) }

        reports = capture_error_reports(RuntimeError) { Buy.sweep(now: now + 1.hour) }
        assert_equal [ bad.id ], reports.map { _1.context[:package_purchase] }
        assert_equal %w[starting paid], [ bad.reload.status, good.reload.status ]
      end
    end

    test "a login with an old WhatsApp number that no longer passes still gets the credit it paid for" do
      sarah.update_columns(roles: [], whatsapp_number: "123")
      with_payments do |fake|
        assert_bought_once(fake, buy.call)
        assert_includes sarah.reload.roles, "student"
      end
    end

    test "the hourly check leaves a try open when Airwallex won't cancel its payment" do
      with_payments do |fake|
        buy.start
        fake.define_singleton_method(:release) { |_id| raise Payments::Unavailable, "timed out" }

        Buy.sweep(now: now + 49.hours)
        assert_equal [ %w[starting abandoned] ], states
      end
    end

    # --- A payment taken for a try that was given up --------------------------------------------------------

    # HiCoach never takes from a try it gave up, and Airwallex cancelled its payment first. These are what is
    # done should Airwallex say otherwise all the same (a payment taken by hand in Airwallex's own pages).
    def sent_back(fake) = fake.refunds.values.map { _1.values_at(:intent_id, :amount_cents) }

    # Someone takes this try's money in Airwallex's own pages. Returns what was taken, as fake.captured lists it.
    def taken_by_hand(fake, purchase)
      fake.approve(purchase.intent_id)
      fake.capture(purchase.intent_id, purchase.due_cents)
      [ purchase.intent_id, purchase.due_cents ]
    end

    test "Airwallex says it took the money of a try that was given up: the money goes back to the card, once, and no credit is given" do
      with_payments do |fake|
        first = PackagePurchase.find_by!(intent_id: buy.start[:intent_id])
        Buy.sweep(now: now + 49.hours)
        assert_equal [ %w[failed abandoned] ], states

        logged = []
        taken_by_hand(fake, first)
        Rails.logger.stub(:error, ->(line) { logged << line }) do
          perform_enqueued_jobs { message_about(first) }
          perform_enqueued_jobs { message_about(first) }
        end
        assert_equal [ [ first.intent_id, 95_500 ] ], sent_back(fake)
        assert_equal [ 95_500 ], first.card_refunds.pluck(:amount_cents)
        assert_match(/#{first.id}.*95500 cents are going back to the card/, logged.sole)
        assert_equal [ %w[failed abandoned] ], states
        assert_empty credit
        assert_not @link.reload.bought?
      end
    end

    test "the same once the link was bought with another payment: the late money goes back, and the purchase is untouched" do
      with_payments do |fake|
        first = PackagePurchase.find_by!(intent_id: buy.start[:intent_id])
        second = buy.call
        assert_equal [ %w[failed replaced], [ "paid", nil ] ], states

        late = taken_by_hand(fake, first)
        perform_enqueued_jobs { message_about(first) }
        assert_equal [ late ], sent_back(fake)
        assert_equal [ %w[failed replaced], [ "paid", nil ] ], states
        assert_bought_once(fake, second, besides: [ late ])
        assert_empty second.card_refunds
      end
    end

    test "the money is taken, its answer lost, and another login buys through the link before HiCoach hears: the first payment goes back" do
      give_card(lisa)
      with_payments do |fake|
        lose_capture_answers(fake)
        refused("card_hold_unavailable") { buy.call }
        lost = tries.sole
        # The link was sent to nobody by name, so Lisa can buy through it while Sarah's try is still open.
        hers = buy(user: lisa).call
        assert_equal [ "paid", hers ], [ hers.status, @link.reload.purchase ]

        perform_enqueued_jobs { message_about(lost) }
        assert_equal [ "failed", "package_link_closed" ], lost.reload.values_at(:status, :failure_code)
        assert_equal [ [ lost.intent_id, 95_500 ] ], sent_back(fake)
        assert_empty credit
        assert_equal [ hers.id ], credit(lisa).map(&:package_purchase_id)
        # Sarah presses again: the link has closed, and nothing more is asked of her card.
        refused("package_link_closed") { buy.call }
        assert_equal [ [ lost.intent_id, 95_500 ], [ hers.intent_id, 95_500 ] ], fake.captured
        assert_equal [ [ lost.intent_id, 95_500 ] ], sent_back(fake)
      end
    end

    test "a hold that turns up on a try that was given up is let go, and nothing is taken" do
      with_payments do |fake|
        first = PackagePurchase.find_by!(intent_id: buy.start[:intent_id])
        Buy.sweep(now: now + 49.hours)
        fake.approve(first.intent_id)

        message_about(first)
        refused("payment_not_approved") { buy.finish(first.intent_id) }
        assert_empty fake.held
        assert_empty fake.captured
        assert_equal [ %w[failed abandoned] ], states
        assert_empty credit
      end
    end

    # --- A promo code's use ---------------------------------------------------------------------------------

    test "a code's use across a lost answer and a second press: one use, one package at the code's price" do
      @code.update!(max_uses: 1)
      give_card(lisa)
      with_payments do |fake|
        lose_capture_answers(fake)
        refused("card_hold_unavailable") { buy("SUMMER").call }
        assert_equal 1, uses

        first = tries.sole
        assert_equal first, buy("SUMMER").call
        assert_bought_once(fake, first, cents: 91_500)
        assert_equal [ 1, first ], [ uses, @code.uses.counted.sole.package_purchase ]
        # The one use is spent: nobody else gets a package with it.
        other = PackageLink.create!(coach_profile: daniel, package: @package)
        refused("promo_code") { buy("SUMMER", user: lisa, link: other).call }
        assert_empty tries(lisa).select(&:paid?)
      end
    end

    test "a code kept for the bank's form, the form approved, and Pay pressed again before the message: one use, one package" do
      with_payments do |fake|
        fake.needs_action = true
        refused("package_needs_approval") { buy("SUMMER").call }
        fake.needs_action = false
        form = PackagePurchase.find_by!(intent_id: buy("SUMMER").start[:intent_id])
        assert_equal [ 1, form ], [ uses, @code.uses.counted.sole.package_purchase ]
        fake.approve(form.intent_id)

        assert_equal form, buy("SUMMER", shown_cents: 91_500).call
        assert_bought_once(fake, form, cents: 91_500)
        assert_equal [ %w[failed needs_approval], [ "paid", nil ] ], states
        assert_equal [ 1, form ], [ uses, @code.uses.counted.sole.package_purchase ]
      end
    end

    test "a try with a code is given up, the code is used on the next try, and the first payment is said to be taken late: one use, one package" do
      with_payments do |fake|
        first = PackagePurchase.find_by!(intent_id: buy("SUMMER").start[:intent_id])
        second = buy("SUMMER").call
        assert_equal [ 1, second ], [ uses, @code.uses.counted.sole.package_purchase ]

        late = taken_by_hand(fake, first)
        perform_enqueued_jobs { message_about(first) }
        # What the first try would have paid, the price after the code, goes back; it gives no second package.
        assert_equal [ [ first.intent_id, 91_500 ] ], [ late ]
        assert_equal [ late ], sent_back(fake)
        assert_bought_once(fake, second, cents: 91_500, besides: [ late ])
        assert_equal [ 1, second ], [ uses, @code.uses.counted.sole.package_purchase ]
      end
    end

    # --- The price on the button ----------------------------------------------------------------------------

    test "the price went up after the page was drawn: the press is refused with the sentence, and nothing is held, taken or recorded" do
      with_payments do |fake|
        shown = PackageLinks::Page.new(@link, sarah, now: Time.current).shown_cents
        @package.update!(price_cents: 150_000)

        error = assert_raises(Requests::Refused) { buy(shown_cents: shown).call }
        assert_equal [ "package_price_changed", "The price changed. Check the new price and try again.", 409 ],
                     [ error.code, error.message, error.http_status ]
        refused("package_price_changed") { buy(shown_cents: shown.to_s).start }
        assert_empty tries
        assert_empty fake.held
        assert_empty fake.captured

        # Pressed again on the page as it now reads.
        shown = PackageLinks::Page.new(@link.reload, sarah, now: Time.current).shown_cents
        assert_bought_once(fake, buy(shown_cents: shown).call, cents: 150_000)
      end
    end

    test "the price went down, or what was sent isn't a price: refused all the same" do
      with_payments do |fake|
        @package.update!(price_cents: 90_000)
        refused("package_price_changed") { buy(shown_cents: 95_500).call }
        refused("package_price_changed") { buy(shown_cents: "S$900").call }
        refused("package_price_changed") { buy(shown_cents: { "a" => 1 }).call }
        assert_empty tries
        assert_empty fake.held
      end
    end

    test "with a code: the price the button showed is the price after the code, and a change to either refuses the press" do
      with_payments do |fake|
        page = PackageLinks::Page.new(@link, sarah, now: Time.current, promo_code: "SUMMER")
        assert_equal [ 91_500, "Pay S$915" ], [ page.shown_cents, page.buy_button ]

        # The coach changed what the code takes off.
        @code.update!(amount_off_cents: 1000)
        refused("package_price_changed") { buy("SUMMER", shown_cents: 91_500).call }
        # The form sent the price without the code's name: never charged the full price unseen.
        refused("package_price_changed") { buy(nil, shown_cents: 91_500).call }
        assert_equal [ 0, [] ], [ uses, tries.to_a ]
        assert_empty fake.held

        assert_bought_once(fake, buy("SUMMER", shown_cents: 94_500).call, cents: 94_500)
        assert_equal 1, uses
      end
    end

    test "a package a code made free: the press says S$0, and is refused when it would now cost something" do
      free = PromoCode.create!(code: "FREE100", coach_profile: daniel, packages: true, weekly_weeks: 1, percent_off: 100)
      with_payments do |fake|
        assert_equal 0, PackageLinks::Page.new(@link, sarah, now: Time.current, promo_code: "FREE100").shown_cents
        free.update!(percent_off: 50)
        refused("package_price_changed") { buy("FREE100", shown_cents: 0).call }
        refused("package_price_changed") { buy("FREE100", shown_cents: "0").start }
        assert_empty tries

        free.update!(percent_off: 100)
        purchase = buy("FREE100", shown_cents: 0).call
        assert_equal [ "paid", 0 ], [ purchase.status, purchase.charged_cents ]
        assert_empty fake.captured
      end
    end

    test "the bank's form: the step is refused when its price is no longer the one it was drawn with, and the kept try is not charged" do
      with_payments do |fake|
        fake.needs_action = true
        refused("package_needs_approval") { buy(shown_cents: 95_500).call }
        fake.needs_action = false
        @package.update!(price_cents: 150_000)

        refused("package_price_changed") { buy(shown_cents: 95_500).start }
        assert_equal [ %w[failed needs_approval] ], states
        assert_empty fake.held

        setup = buy(shown_cents: 150_000).start
        assert_equal 150_000, fake.intent(setup[:intent_id]).amount_cents
      end
    end

    test "an app build that sends no price is charged the price as it is now, as before" do
      with_payments do |fake|
        @package.update!(price_cents: 150_000)
        assert_bought_once(fake, buy.call, cents: 150_000)
      end
    end

    test "on a site with payments off the price is compared too: no credit is given at a price nobody was shown" do
      @package.update!(price_cents: 150_000)
      refused("package_price_changed") { buy(shown_cents: 95_500).call }
      assert_empty credit
      assert_equal "paid", buy(shown_cents: 150_000).call.status
    end
  end
end
