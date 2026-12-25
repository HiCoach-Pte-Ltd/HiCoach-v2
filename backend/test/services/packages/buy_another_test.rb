require "test_helper"

# Pay pressed for a package she still has credit of: she is asked first, and "Buy another" buys it (Joshua, M257).
# Sarah buys Daniel's 2 hours of tennis for S$190, to use within 4 weeks. Sat 12 Dec 2026, 8:45 am.
module Packages
  class BuyAnotherTest < ActiveJob::TestCase
    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)
    def link(payer: nil) = PackageLink.create!(coach_profile: daniel, package: @package, payer: payer)
    def press(have = nil, service: Buy, link: self.link, user: sarah, **more)
      service.new(link, user, now: Time.current, latest_purchase: newest, have_minutes: have, **more)
    end
    # The newest purchase, as the page they press on says when it was just opened.
    def newest = Buy.latest_purchase(@package, sarah)
    def refused(&) = assert_raises(Requests::Refused, &).then { [ _1.code, _1.message ] }
    def book(day, hours, status: "confirmed")
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-#{day} 10:00"), ends_at: t("2026-12-#{day} 10:00") + hours.hours, status: status)
    end

    HAS_2 = [ "package_have_some", "You still have 2 h of this package. It expires on 9 Jan 2027. Nothing has been taken." ].freeze
    HAS_1 = [ "package_have_some", "You still have 1 h of this package. It expires on 9 Jan 2027. Nothing has been taken." ].freeze

    setup do
      travel_to t("2026-12-12 08:45")
      @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 2, price_cents: 19_000, expiry_weeks: 4)
      give_card(sarah)
    end

    def first(auto_renew: false) = press(auto_renew: auto_renew).call.tap { travel 1.day }

    test "with credit left Pay takes nothing and says what she has, by card, in the bank's form and by PayNow, renewing or not" do
      [ false, true ].each do |renews|
        travel_to t("2026-12-12 08:45")
        with_paynow do |fake|
          first(auto_renew: renews)
          assert_equal [ HAS_2 ] * 3, [ -> { press.call }, -> { press.start }, -> { press(service: PayNow).start } ].map { refused(&_1) }
          assert_equal [ 1, [], 1 ], [ fake.captured.size, fake.held, PackagePurchase.where(payer: sarah).count ]
        end
        CreditUse.delete_all
        CreditBatch.where(payer: sarah).destroy_all
        PackagePurchase.where(payer: sarah).delete_all
      end
    end

    test "Buy another buys it, by card, with her bank and by PayNow" do
      with_paynow do |fake|
        first
        press(120).call
        travel 1.day
        by_bank = press(240, link: (approved = link)).start[:intent_id]
        fake.approve(by_bank)
        assert_predicate press(link: approved).finish(by_bank), :paid?, "her yes was for the payment begun"
        travel 1.day
        code = press(360, service: PayNow, link: (scanned = link)).start[:intent_id]
        pay_paynow(fake, code)
        assert_predicate press(service: PayNow, link: scanned).finish(code), :paid?
        assert_equal 8 * 60, CreditBatch.where(payer: sarah, package_purchase: PackagePurchase.paid.where(package: @package)).sum(:minutes)
      end
    end

    # No time limit: the page can have been open for days.
    test "she has more than she was told, because it renewed or a lesson was cancelled since: she is asked again" do
      with_payments do |fake|
        first(auto_renew: true)
        lesson = book(20, 1)
        assert_equal HAS_1, refused { press.call }
        Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call
        assert_equal HAS_2, refused { press(60).call }
        book(20, 2)
        Renew.new(PackagePurchase.find_by!(payer: sarah), now: Time.current).call
        travel 3.days
        assert_equal [ "package_have_some", "You still have 2 h of this package. It expires on 10 Jan 2027. Nothing has been taken." ], refused { press(60).call }
        assert_equal 2, fake.captured.size
        press(120).call
        assert_equal 3, fake.captured.size
      end
    end

    # In another tab: 2 h left, "Buy another", 2 h booked, so 2 h are left again.
    test "an old Buy another pressed again, once the hours left are the same: she is asked again, by card, bank and PayNow" do
      with_paynow do |fake|
        first
        old = newest
        assert_predicate press(120, latest_purchase: old).call, :paid?
        book(20, 2)
        travel 30.minutes
        [ [ Buy, :call ], [ Buy, :start ], [ PayNow, :start ] ].each do |service, by|
          assert_equal "package_have_some", refused { press(120, service: service, latest_purchase: old).public_send(by) }.first
        end
        assert_equal 2, fake.captured.size
        press(120).call
        assert_equal 3, fake.captured.size
      end
    end

    test "it renewed since the question, and the hours left are the same: she is asked again" do
      with_payments do |fake|
        first(auto_renew: true)
        old = newest
        book(20, 2)
        Renew.new(PackagePurchase.find_by!(payer: sarah), now: Time.current).call
        travel 1.hour
        assert_equal "package_have_some", refused { press(120, latest_purchase: old).call }.first
        assert_equal 2, fake.captured.size
      end
    end

    test "she has less than she was told: her yes still counts" do
      with_payments do |fake|
        first
        book(20, 1)
        press(120).call
        assert_equal 2, fake.captured.size
      end
    end

    test "all of it booked or asked for, or past its last day: no question" do
      with_payments do |fake|
        first
        book(20, 1)
        book(21, 1, status: "waiting_for_coach")
        press(-5).call
        travel_to t("2027-01-15 09:00")
        press.call
        assert_equal 3, fake.captured.size
      end
    end

    test "another package, and the same one for another login, are bought without a question" do
      with_payments do |fake|
        first
        give_card(users(:marcus))
        press(user: users(:marcus)).call
        @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 5, price_cents: 45_000, expiry_weeks: 4)
        press.call
        assert_equal [ 19_000, 19_000, 45_000 ], fake.captured.map(&:last)
      end
    end

    # Joshua, 25 Dec 2026: instead of a wait, "you just bought a package, and are you sure you want to buy another?"
    JUST_BOUGHT = "You just bought this package, at 8:45 am, and".freeze
    SURE = "Are you sure you want to buy another? Nothing has been taken.".freeze

    test "she bought it minutes ago: she is asked, on a page just opened too, by card, bank and PayNow, and a yes buys at once" do
      with_paynow do |fake|
        press.call
        travel 1.minute
        assert_equal [ [ "package_have_some", "#{JUST_BOUGHT} you have 2 h of it left. #{SURE}" ] ] * 3,
                     [ -> { press.call }, -> { press.start }, -> { press(service: PayNow).start } ].map { refused(&_1) }
        assert_equal [ 1, [] ], [ fake.captured.size, fake.held ]
        press(120).call
        assert_equal 2, fake.captured.size, "no wait, and only one question"
      end
    end

    test "it is just bought for 10 minutes; then the question is about what she has, and with all of it booked there is none" do
      with_payments do |fake|
        press.call
        travel 10.minutes
        assert_match JUST_BOUGHT, refused { press.call }.last
        travel 1.second
        assert_equal HAS_2, refused { press.call }
        travel_to t("2026-12-12 08:50")
        PackagePurchase.where(payer: sarah).update_all(auto_renew: false)
        book(20, 2)
        assert_equal "#{JUST_BOUGHT} lessons you have booked use all of its credit. #{SURE}", refused { press.call }.last
        assert_match JUST_BOUGHT, refused { press(latest_purchase: nil).call }.last, "a build that doesn't say which was her newest"
        travel 6.minutes
        press.call
        assert_equal 2, fake.captured.size
      end
    end

    test "all of it booked and a yes: it buys. The same yes in another tab asks again, about the newer one" do
      with_payments do |fake|
        press(auto_renew: false).call
        book(20, 2)
        old = newest
        travel 1.minute
        press(0).call
        travel 1.minute
        assert_equal "You just bought this package, at 8:46 am, and you have 2 h of it left. #{SURE}", refused { press(0, latest_purchase: old).call }.last
        assert_equal 2, fake.captured.size
      end
    end

    test "just bought by the other parent, or another package: nothing is asked" do
      with_payments do |fake|
        press.call
        give_card(users(:marcus))
        press(user: users(:marcus), latest_purchase: Buy.latest_purchase(@package, users(:marcus))).call
        @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 5, price_cents: 45_000, expiry_weeks: 4)
        press.call
        assert_equal 3, fake.captured.size
      end
    end

    test "the answer to Buy another is lost: pressed again, with or without the yes, it is the same payment" do
      with_payments do |fake|
        first
        [ 120, nil ].each do |again|
          have = Credits.package_balance(@package, sarah, now: Time.current).minutes
          before = fake.captured.size
          open, take = link, fake.method(:capture)
          fake.stub(:capture, ->(*args) { take.call(*args); raise Payments::Unavailable, "lost" }) do
            assert_equal "card_hold_unavailable", refused { press(have, link: open).call }.first
          end
          assert_predicate press(again && have, link: open).call, :paid?
          assert_equal before + 1, fake.captured.size
          travel 1.day
        end
      end
    end

    test "a promo code that takes the whole price is asked about too, and its use isn't counted by the press that is refused" do
      code = PromoCode.create!(code: "FREE", coach_profile: daniel, percent_off: 100, packages: true, weekly_weeks: 1)
      with_payments do |fake|
        first
        assert_equal HAS_2, refused { press(promo_code: "FREE").call }
        assert_equal 0, code.uses.count
        assert_predicate press(120, promo_code: "FREE").call, :paid?
        assert_equal [ 1, 1 ], [ code.uses.counted.count, fake.captured.size ]
      end
    end

    test "with two of them it says the first to expire" do
      with_payments do
        first
        press(120).call
        travel 1.day
        assert_equal "You still have 4 h of this package. 2 h of it expires on 9 Jan 2027. Nothing has been taken.", refused { press.call }.last
      end
    end

    def opened(link) = PackageLinks::Page.new(link, sarah, now: Time.current).latest_purchase
    def seen(page, **more) = Buy.new(link, sarah, now: Time.current, latest_purchase: page, auto_renew: false, **more)
    ALL_BOOKED = "and lessons you have booked use all of its credit. Nothing has been taken.".freeze

    # Question M258: her laptop has had the page open since before she bought it on her phone.
    test "a page opened before she bought it asks first, also when lessons use all of it; one opened since asks nothing" do
      with_paynow do |fake|
        old = opened(link)
        first
        book(20, 2)
        asks = [ "package_have_some", "You bought this package on Sat 12 Dec at 8:45 am, #{ALL_BOOKED}" ]
        assert_equal asks, refused { seen(old).call }
        assert_equal asks, refused { seen(old).start }
        assert_equal asks, refused { PayNow.new(link, sarah, now: Time.current, latest_purchase: old).start }
        assert_equal 1, fake.captured.size
        seen(opened(link)).call
        travel 30.minutes
        book(21, 2)
        assert_match "You bought this package at 8:45 am, and lessons", refused { seen(old).call }.last
        assert_equal 2, fake.captured.size
        seen(nil).call
        assert_equal 3, fake.captured.size, "a press that doesn't say which was her newest, as before"
      end
    end

    test "a page opened before it renewed asks too, and says that it renewed" do
      with_payments do |fake|
        first(auto_renew: true)
        old = opened(link)
        book(20, 2)
        Renew.new(PackagePurchase.find_by!(payer: sarah), now: Time.current).call
        PackagePurchase.where(payer: sarah).update_all(auto_renew: false)
        travel 1.hour
        book(21, 2)
        assert_equal "This package renewed by itself at 8:45 am, #{ALL_BOOKED}", refused { seen(old).call }.last
        assert_equal 2, fake.captured.size
      end
    end

    test "all booked and its money went back since: nothing is asked" do
      with_payments do |fake|
        old = opened(link)
        bought = first
        book(20, 2)
        CardRefund.create!(package_purchase: bought, amount_cents: 19_000, status: "sent", request_id: SecureRandom.uuid)
        seen(old).call
        assert_equal 2, fake.captured.size
      end
    end

    test "the money of the newer one went back since: an older page is asked about the one she kept, a page that knew that one isn't" do
      with_payments do |fake|
        old = opened(link)
        kept = first
        knew = opened(link)
        book(20, 2)
        newer = seen(knew).call
        CardRefund.create!(package_purchase: newer, amount_cents: 19_000, status: "sent", request_id: SecureRandom.uuid)
        newer.credit_batch.destroy!
        travel 1.day
        assert_equal "You bought this package on Sat 12 Dec at 8:45 am, #{ALL_BOOKED}", refused { seen(old).call }.last
        assert_equal kept.id, knew
        assert_equal 2, fake.captured.size
        seen(knew).call
        assert_equal 3, fake.captured.size
      end
    end

    # What a page opened now says of it, on hicoach.app and in the app: nothing is asked there.
    def says = PackageLinks::Page.new(link, sarah, now: Time.current).bought_lately_line

    test "a page opened since says for a day that she bought it, while lessons use all of it" do
      with_payments do
        assert_nil says
        press(auto_renew: false).call
        assert_nil says, "she has credit left, which the page says"
        book(20, 2)
        line = "You bought this package at 8:45 am, and lessons you have booked use all of its credit."
        assert_equal line, says
        in_app = Student::App::PackageLinkScreen.new(PackageLinks::Page.new(link, sarah, now: Time.current)).call[:buy][:payment_line]
        assert_operator in_app, :start_with?, "#{line} "
        assert_operator in_app, :end_with?, " S$190 is taken from your card now for 2 hours of tennis with Daniel."
        travel 24.hours - 1.minute
        assert_equal line.sub("at 8", "on Sat 12 Dec at 8"), says
        travel 1.minute
        assert_nil says
      end
    end

    test "a lesson the coach hasn't accepted yet: the page and the question say booked or asked for" do
      with_payments do
        old = opened(link)
        press(auto_renew: false).call
        book(20, 1)
        book(21, 1, status: "waiting_for_coach")
        assert_equal "#{JUST_BOUGHT} lessons you have booked or asked for use all of its credit. #{SURE}", refused { press.call }.last
        travel 1.hour
        line = "You bought this package at 8:45 am, and lessons you have booked or asked for use all of its credit."
        assert_equal line, says
        assert_equal [ "package_have_some", "#{line} Nothing has been taken." ], refused { seen(old).call }
      end
    end

    test "the page says that it renewed, and nothing of a purchase whose money went back" do
      with_payments do
        bought = press(auto_renew: true).call
        book(20, 2)
        travel 1.hour
        Renew.new(bought, now: Time.current).call
        book(21, 2)
        assert_equal "This package renewed by itself at 9:45 am, and lessons you have booked use all of its credit.", says
        PackagePurchase.where(payer: sarah).find_each { |paid| CardRefund.create!(package_purchase: paid, amount_cents: 19_000, status: "sent", request_id: SecureRandom.uuid) }
        assert_nil says
      end
    end
  end
end
