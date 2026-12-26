require "test_helper"

# Buying a package by PayNow (spec, "PayNow at package checkout"). Sat 12 Dec 2026, 8:45 am. Daniel's 10 hours
# of tennis cost S$955. Sarah Koh buys, with no saved card unless a test gives her one.
module Packages
  class PayNowTest < ActiveJob::TestCase
    def now = t("2026-12-12 08:45")
    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)
    def lisa = users(:lisa)

    setup do
      travel_to now
      CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
      @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
      @link = PackageLink.create!(coach_profile: daniel, package: @package)
    end

    def paynow(user = sarah, **more) = PayNow.new(@link.reload, user, now: Time.current, **more)
    def by_card(user = sarah, **more) = Buy.new(@link.reload, user, now: Time.current, **more)
    def open_code(user = sarah, **more) = PackagePurchase.find_by!(intent_id: paynow(user, **more).start.fetch(:intent_id))
    def credit(user = sarah) = CreditBatch.where(payer: user, coach_profile: daniel)
    def refused(code, &press) = assert_equal(code, assert_raises(Requests::Refused, &press).code)
    def sent_back(fake) = fake.refunds.values.map { _1.values_at(:intent_id, :amount_cents) }

    # Airwallex won't cancel a payment whose code can still be paid.
    def keep_codes_open(fake) = fake.define_singleton_method(:release) { |_| raise Payments::Unavailable, "still open" }

    test "nothing is opened while PayNow is off" do
      with_payments { refused("paynow_unavailable") { paynow.start } }
      assert_empty PackagePurchase.where(payer: sarah)
    end

    test "no saved card is needed: the money is taken at once, and the credit and the coach's money follow the package's fee" do
      @package.update!(payout: "upfront")
      with_paynow do |fake|
        purchase = open_code(shown_cents: "95500")
        assert_equal [ "starting", true, 95_500 ], [ purchase.status, purchase.paynow?, fake.intent(purchase.intent_id).amount_cents ]
        assert_empty credit

        pay_paynow(fake, purchase.intent_id)
        assert_equal purchase, by_card.finish(purchase.intent_id)

        assert_equal [ "paid", 95_500 ], [ purchase.reload.status, purchase.charged_cents ]
        assert_equal [ 600, Date.new(2027, 12, 11) ], [ credit.sole.minutes, credit.sole.expires_on ]
        # S$955 less 3.6% + S$0.50 + S$0.50 an hour, as when paid by card.
        assert_equal [ [ "package_upfront", 91_512 ] ], CoachEarning.where(package_purchase: purchase).pluck(:source, :amount_cents)
        assert_equal 1, Notification.where(user: daniel.user, kind: "package_bought").count
        assert_equal "You bought 10 hours of tennis with Daniel: you paid S$955 by PayNow. 10 h of credit is left to book with Daniel. " \
                     "The credit lasts until 11 Dec 2027.", Push::Words.new(Notification.find_by!(user: sarah, kind: "package_bought_by_you")).message.body
      end
    end

    test "it renews by itself only with a saved card, and never when the student left the box unticked" do
      with_paynow do
        assert_not open_code(auto_renew: true).auto_renew
        give_card(sarah)
        assert open_code(auto_renew: true).auto_renew
        assert_not open_code(auto_renew: false).auto_renew
      end
    end

    test "a promo code is refused and its use isn't counted" do
      code = PromoCode.create!(code: "SUMMER", coach_profile: daniel, packages: true, weekly_weeks: 1, amount_off_cents: 4000)
      with_paynow { refused("paynow_promo_code") { paynow(promo_code: "SUMMER").start } }
      assert_empty code.uses
      assert_empty PackagePurchase.where(payer: sarah)
    end

    test "a price that changed since the button was drawn is refused" do
      with_paynow { refused("package_price_changed") { paynow(shown_cents: "90000").start } }
      assert_empty PackagePurchase.where(payer: sarah)
    end

    test "checking before the money has come gives no credit and says not to pay again" do
      with_paynow do
        purchase = open_code
        refused("paynow_not_in") { by_card.finish(purchase.intent_id) }
        assert_equal "starting", purchase.reload.status
        assert_empty credit
      end
    end

    test "Airwallex's message, a second one, the hourly check and the page give the credit once" do
      with_paynow do |fake|
        purchase = open_code
        pay_paynow(fake, purchase.intent_id)
        2.times { Buy.settle(PackagePurchase.find(purchase.id), now: Time.current) }
        travel 1.hour
        Buy.sweep(now: Time.current)
        by_card.finish(purchase.intent_id)
        assert_equal({ done: true }, paynow.start)
        assert_equal 1, credit.count
        assert_empty sent_back(fake)
      end
    end

    test "a page closed after paying: the hourly check gives the credit, also once PayNow is switched off" do
      with_paynow do |fake|
        purchase = open_code
        pay_paynow(fake, purchase.intent_id)
        ENV["AIRWALLEX_PAYNOW"] = "0"
        travel 11.minutes
        Buy.sweep(now: Time.current)
        assert_equal [ "paid", 600 ], [ purchase.reload.status, credit.sole.minutes ]
      end
    end

    test "a new code cancels the last one first, and one that was paid is the purchase" do
      with_paynow do |fake|
        first = open_code
        second = open_code
        assert_equal [ [ first.intent_id ], "failed" ], [ fake.released, first.reload.status ]

        pay_paynow(fake, second.intent_id)
        give_card(sarah)
        # Pay by card pressed in another tab: nothing is asked of the card.
        assert_equal second, by_card.call
        assert_equal [ [ second.intent_id, 95_500 ] ], fake.captured
        assert_equal 1, credit.count
      end
    end

    test "while Airwallex won't cancel the open code, nothing else can be paid, and its money still buys the package" do
      give_card(sarah)
      with_paynow do |fake|
        purchase = open_code
        keep_codes_open(fake)
        refused("paynow_still_open") { by_card.call }
        refused("paynow_still_open") { paynow.start }
        assert_equal [ "starting", 1 ], [ purchase.reload.status, PackagePurchase.where(payer: sarah).count ]
        assert_empty fake.held

        pay_paynow(fake, purchase.intent_id)
        assert_equal purchase, by_card.call
        assert_equal [ [ purchase.intent_id, 95_500 ] ], fake.captured
      end
    end

    test "her account was switched off while the code was open: all of it goes back, and she isn't told in an app she can't open" do
      with_paynow do |fake|
        purchase = open_code
        sarah.update_columns(switched_off_at: Time.current)
        travel 2.days + 1.hour
        Buy.sweep(now: Time.current)
        pay_paynow(fake, purchase.intent_id)
        Buy.settle(PackagePurchase.find(purchase.id), now: Time.current)
        perform_enqueued_jobs(only: CardRefundsJob)
        assert_equal [ [ purchase.intent_id, 95_500 ] ], sent_back(fake)
        assert_empty Notification.where(user: sarah, kind: "package_money_back")
      end
    end

    test "paid after it was given up: no credit, and all of it goes back once" do
      with_paynow do |fake|
        purchase = open_code
        travel 2.days + 1.hour
        Buy.sweep(now: Time.current)
        assert_equal %w[failed abandoned], purchase.reload.values_at(:status, :failure_code)

        pay_paynow(fake, purchase.intent_id)
        2.times { Buy.settle(PackagePurchase.find(purchase.id), now: Time.current) }
        notice = Notification.where(kind: "package_money_back").sole
        assert_equal [ sarah, "Your S$955 is going back", "The S$955 you paid by PayNow for 10 hours of tennis with Daniel gave you no credit. " \
                                                          "All of it is going back to the bank account you paid from. It can take a few days to show.", "/my/packages" ],
                     [ notice.user, notice.title, notice.body, Push::Words.for(notice).address ]
        perform_enqueued_jobs(only: CardRefundsJob)
        assert_empty credit
        assert_equal [ [ purchase.intent_id, 95_500 ] ], sent_back(fake)
        refused("paynow_sent_back") { by_card.finish(purchase.intent_id) }
        assert_equal "The S$955 you paid by PayNow is going back to the bank account you paid from. It can take a few days to show.",
                     PackageLinks::Page.new(@link.reload, sarah, now: Time.current).sent_back_line
        assert_nil PackageLinks::Page.new(@link, lisa, now: Time.current).sent_back_line
        CardRefund.sole.update!(status: "done")
        assert_equal "The S$955 you paid by PayNow went back to the bank account you paid from. It can take a few days to show.",
                     PackageLinks::Page.new(@link, sarah, now: Time.current).sent_back_line
      end
    end

    test "money that came too late goes back even when the notice about it can't be written" do
      with_paynow do |fake|
        purchase = open_code
        travel 2.days + 1.hour
        Buy.sweep(now: Time.current)
        pay_paynow(fake, purchase.intent_id)
        # As the database fails: whatever else was done in the same step is lost with it.
        failing = ->(**) { ActiveRecord::Base.connection.execute("SELECT 1/0") }
        assert_error_reported(ActiveRecord::StatementInvalid) do
          Notify.stub(:record, failing) { Buy.settle(PackagePurchase.find(purchase.id), now: Time.current) }
        end
        perform_enqueued_jobs(only: CardRefundsJob)
        assert_equal [ [ purchase.intent_id, 95_500 ] ], sent_back(fake)
      end
    end

    test "PayNow money that can't go back: the student is told once, and the link's page says so" do
      with_paynow do |fake|
        purchase = open_code
        travel 2.days + 1.hour
        Buy.sweep(now: Time.current)
        pay_paynow(fake, purchase.intent_id)
        Buy.settle(PackagePurchase.find(purchase.id), now: Time.current)
        fake.refuse_refund = true
        perform_enqueued_jobs(only: CardRefundsJob)
        notice = Notification.where(kind: "refund_failed").sole
        assert_equal [ sarah, "The S$955 you paid for 10 hours of tennis with Daniel, which gave you no credit, couldn't be sent back to the bank account you paid from. HiCoach sorts that out.",
                       "/my/packages" ], [ notice.user, notice.body, Push::Words.for(notice).address ]
        line = -> { PackageLinks::Page.new(@link.reload, sarah, now: Time.current).sent_back_line }
        assert_equal "The S$955 you paid by PayNow couldn't be sent back to the bank account you paid from.", line.call
        purchase.card_refunds.sole.update!(failure_reason: "S$20 #{CardRefund::BACK_BY_HAND}, so this wasn't sent")
        assert_equal "The S$955 you paid by PayNow isn't sent to the bank account you paid from for now, because money from this payment already went back another way.", line.call
        purchase.card_refunds.sole.update!(settled_by: users(:nina), settled_at: Time.current, settled_note: "Paid by bank transfer")
        assert_equal "The S$955 you paid by PayNow was settled another way.", line.call
      end
    end

    test "someone else bought through the link first: the PayNow money goes back" do
      with_paynow do |fake|
        purchase = open_code
        give_card(lisa)
        by_card(lisa).call
        pay_paynow(fake, purchase.intent_id)
        Buy.settle(PackagePurchase.find(purchase.id), now: Time.current)
        perform_enqueued_jobs(only: CardRefundsJob)
        assert_equal [ "failed", [ [ purchase.intent_id, 95_500 ] ] ], [ purchase.reload.status, sent_back(fake) ]
        assert_equal [ 0, 1 ], [ credit.count, credit(lisa).where(package_purchase: @link.reload.purchase).count ]
      end
    end

    # The spec's rule for every package payment: once the money is taken, the credit is given.
    test "the coach pauses the package while the code is open: what was paid still buys it" do
      with_paynow do |fake|
        purchase = open_code
        @package.update!(status: "paused")
        pay_paynow(fake, purchase.intent_id)
        assert_equal "paid", by_card.finish(purchase.intent_id).status
        assert_equal 600, credit.sole.minutes
      end
    end

    # As a card's hold is let go then (Buy.take): the student has all of it back, HiCoach's fee too.
    test "the coach was switched off or removed while the code was open: no credit, and all of it goes back once" do
      with_paynow do |fake|
        purchase = open_code
        daniel.user.update!(switched_off_at: now)
        pay_paynow(fake, purchase.intent_id)
        2.times { Buy.settle(PackagePurchase.find(purchase.id), now: Time.current) }
        daniel.update!(removed_at: now)
        PayBack.sweep(now: Time.current)
        perform_enqueued_jobs(only: CardRefundsJob)
        assert_equal "failed", purchase.reload.status
        assert_empty credit
        assert_empty CoachEarning.where(package_purchase: purchase)
        assert_equal [ [ purchase.intent_id, 95_500 ] ], sent_back(fake)
        refused("paynow_sent_back") { by_card.finish(purchase.intent_id) }
      end
    end

    test "a removed coach's unused credit goes back to the bank account it was paid from, and the student is told so" do
      with_paynow do |fake|
        purchase = open_code
        pay_paynow(fake, purchase.intent_id)
        by_card.finish(purchase.intent_id)
        daniel.update!(removed_at: now)
        PayBack.call(daniel, now: now)
        perform_enqueued_jobs(only: CardRefundsJob)

        assert_equal [ [ purchase.intent_id, 91_512 ] ], sent_back(fake)
        notice = Notification.where(user: sarah, kind: "package_paid_back").sole
        assert_includes Push::Words.new(notice).message.body, "S$915.12 is going back to the bank account you paid from: what that credit was worth"
        refund = purchase.card_refunds.sole
        refund.update!(status: "done")
        assert_equal "sent to the bank account it was paid from", refund.standing
      end
    end
  end
end
