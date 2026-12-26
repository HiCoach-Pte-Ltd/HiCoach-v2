require "test_helper"

module Packages
  # Lisa has lessons with Daniel booked on her card and buys a package they use all of: what the page says is taken
  # besides its price, and what her card then pays. Sat 12 Dec 2026, 8:45 am.
  class RenewsAgainTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper

    setup do
      travel_to t("2026-12-12 08:45")
      give_card(lisa)
      CreditBatch.where(payer: lisa).destroy_all
      Lesson.where(payer: lisa).update_all(status: "cancelled", reserved_credit_minutes: 0)
      CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
      @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 2, price_cents: 15_000)
      @link = PackageLink.create!(coach_profile: daniel, package: @package, payer: lisa)
    end

    def daniel = coach_profiles(:daniel)
    def lisa = users(:lisa)
    def lessons(count, minutes: 60, **) = Array.new(count) { |week| lesson(t("2026-12-14 10:00") + week.weeks, minutes, **) }
    def lesson(at, minutes, **) = create_confirmed(learner: :chloe, payer: lisa, starts_at: at, ends_at: at + minutes.minutes, **)
    # 4 weeks of an hour, once Daniel accepts.
    def weekly_request
      RecurringSeries.create!(coach_profile: daniel, sport: sports(:tennis), learner: learners(:chloe), payer: lisa, weekday: 1, start_minute: 600,
                              duration_minutes: 60, rate_cents: 8000, starts_on: Date.new(2026, 12, 14), status: "waiting_for_coach")
    end

    def said = PackageLinks::Page.new(@link, lisa, now: Time.current).renews_too_line

    def buy(renews: true)
      perform_enqueued_jobs(only: RenewPackageJob) { Buy.new(@link, lisa, now: Time.current, auto_renew: renews).call }
      PackagePurchase.where(payer: lisa, renewed_from: nil).sole
    end

    { 1 => 0, 2 => 1, 3 => 1, 4 => 2, 5 => 2, 7 => 3 }.each do |booked, renewals|
      test "#{booked} hours booked and a package of 2: what is said is what the card pays, #{renewals} more" do
        lessons(booked)
        with_payments do |bank|
          words = { 0 => nil,
                    1 => "With \"Renew automatically\" on, it renews at once: another S$150 is taken from your card, as your coming lessons use all of its credit.",
                    2 => "With \"Renew automatically\" on, it renews at once: another S$300 is taken from your card for 2 more packages, as your coming lessons use all of their credit.",
                    3 => "With \"Renew automatically\" on, it renews at once: another S$450 is taken from your card for 3 more packages, as your coming lessons use all of their credit." }
          words[renewals] ? assert_equal(words[renewals], said) : assert_nil(said)
          in_the_app = Student::App::PackageLinkScreen.new(PackageLinks::Page.new(@link, lisa, now: Time.current)).call[:buy]
          assert_equal renewals.zero?, in_the_app[:auto_renew][:checked]
          buy
          assert_equal [ 15_000 ] * (renewals + 1), bank.captured.map(&:last)
        end
      end
    end

    # A page read with `before` hours booked, and pressed with `after`: what the first press says, and what her card pays at the next.
    [ [ 1, 2, 2 ], [ 2, 4, 3 ], [ 4, 2, 2 ] ].each do |before, after, payments|
      test "#{before} hours booked when the page was read and #{after} by the press: nothing is bought until what renewing takes is read" do
        booked = lessons(before)
        with_payments do |bank|
          page = PackageLinks::Page.new(@link, lisa, now: Time.current)
          press = ->(shown) { Buy.new(@link.reload, lisa, now: Time.current, auto_renew: true, shown_cents: "15000", shown: shown).call }
          old = page.shown
          after > before ? (before...after).each { lesson(t("2026-12-14 10:00") + _1.weeks, 60) } : booked.drop(after).each { |one| one.update!(status: "cancelled") }

          refused = assert_raises(Requests::Refused) { press.call(old) }
          assert_equal [ "shown_changed", "What renewing takes from your card has changed, so nothing is bought yet. Check it and press again." ], [ refused.code, refused.message ]
          assert_empty bank.captured
          assert_empty PackagePurchase.where(payer: lisa)

          perform_enqueued_jobs(only: RenewPackageJob) { press.call(PackageLinks::Page.new(@link, lisa, now: Time.current).shown) }
          assert_equal [ 15_000 ] * payments, bank.captured.map(&:last)
        end
      end
    end

    test "with the box off, on an app that sends nothing and on a page from before: only the price and the weeks are compared" do
      lessons(1)
      [ [ false, "52+0", 1 ], [ true, nil, 2 ], [ true, "52", 2 ] ].each do |renews, shown, payments|
        PackagePurchase.where(payer: lisa).destroy_all
        CreditBatch.where(payer: lisa).destroy_all
        Lesson.where(payer: lisa).update_all(status: "cancelled", reserved_credit_minutes: 0)
        lessons(2)
        link = PackageLink.create!(coach_profile: daniel, package: @package, payer: lisa)
        with_payments do |bank|
          perform_enqueued_jobs(only: RenewPackageJob) { Buy.new(link, lisa, now: Time.current, auto_renew: renews, shown_cents: "15000", shown: shown).call }
          assert_equal [ 15_000 ] * payments, bank.captured.map(&:last), [ renews, shown ].inspect
        end
      end
    end

    test "turning it on from a page read before more lessons were booked: nothing is turned on until what follows is read" do
      lessons(2)
      with_payments do |bank|
        purchase = buy(renews: false)
        line = -> { Student::Home.new(User.find(lisa.id), now: Time.current).coaches.flat_map(&:renewals).sole }
        on = ->(shown) { AutoRenew.on(purchase.reload, lisa, now: Time.current, shown_cents: "15000", shown: shown) }
        old = line.call
        assert_equal [ "0", 15_000 ], [ old.shown, old.now_cents ]
        [ 2, 3 ].each { lesson(t("2026-12-14 10:00") + _1.weeks, 60) }

        refused = assert_raises(Requests::Refused) { on.call(old.shown) }
        assert_equal [ "renew_price_not_shown", "Nothing is bought yet. Turning this on now buys the next package for S$150. Then it renews at once: " \
                       "another S$150 is taken from your card, as your coming lessons use all of its credit." ], [ refused.code, refused.message ]
        assert_equal [ false, 1 ], [ purchase.reload.auto_renew, bank.captured.size ]

        perform_enqueued_jobs(only: RenewPackageJob) { on.call(line.call.shown) }
        assert_equal [ 15_000 ] * 3, bank.captured.map(&:last)
      end
    end

    test "with the box off only the package itself is paid, and turning it on later says what follows, as it is then paid" do
      lessons(4)
      with_payments do |bank|
        purchase = buy(renews: false)
        assert_equal [ 15_000 ], bank.captured.map(&:last)
        line = -> { Student::Home.new(User.find(lisa.id), now: Time.current).coaches.flat_map(&:renewals).sole }
        then_line = "Then it renews at once: another S$150 is taken from your card, as your coming lessons use all of its credit."
        assert_equal [ "Turning this on buys the next package now: S$150 from your card. #{then_line}", "Turn on and pay S$150" ], [ line.call.now_line, line.call.button_line ]
        refused = assert_raises(Requests::Refused) { AutoRenew.on(purchase, lisa, now: Time.current, shown_cents: nil) }
        assert_equal "Nothing is bought yet. Turning this on now buys the next package for S$150. #{then_line}", refused.message

        perform_enqueued_jobs(only: RenewPackageJob) { AutoRenew.on(purchase.reload, lisa, now: Time.current, shown_cents: 15_000) }
        assert_equal [ 15_000 ] * 3, bank.captured.map(&:last)
      end
    end

    test "a lesson that waits for Daniel: it says the most, and no more than that is paid when he accepts" do
      lessons(1)
      request = create_request(learner: :chloe, payer: lisa, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
      with_payments do |bank|
        assert_equal "With \"Renew automatically\" on, it can renew soon: up to S$150 more is taken from your card, as your coming lessons can use all of its credit.", said
        buy
        assert_equal [ 15_000 ], bank.captured.map(&:last)
        perform_enqueued_jobs(only: RenewPackageJob) { Requests::AcceptBooking.new(daniel, request.reload, now: Time.current).call }
        assert_equal [ 15_000 ] * 2, bank.captured.map(&:last)
      end
    end

    # What her card pays in all, by how much credit she has when she buys: 4 one-hour weeks are asked for.
    [ [ 0, "S$300", 2 ], [ 60, "S$150", 1 ], [ 120, "S$150", 1 ], [ 180, nil, 0 ] ].each do |left, more, renewals|
      test "a weekly lesson that waits for Daniel counts the weeks he makes by accepting it, less the #{left} minutes she has" do
        series = weekly_request
        if left.positive?
          CreditBatch.create!(payer: lisa, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: left,
                              added_at: 1.day.ago, expires_on: Date.new(2027, 3, 1))
        end
        with_payments do |bank|
          line = "With \"Renew automatically\" on, it can renew soon: up to #{more} more is taken from your card, as your coming lessons can use all of its credit."
          more ? assert_equal(line, said) : assert_nil(said)
          buy
          assert_equal [ 15_000 ], bank.captured.map(&:last)
          perform_enqueued_jobs(only: RenewPackageJob) { Requests::AcceptSeries.new(daniel, series, now: Time.current).call }
          assert_equal [ 15_000 ] * (renewals + 1), bank.captured.map(&:last)
        end
      end
    end

    test "a package she has that renews too: both renewals are said, and both are what the card pays once Daniel accepts" do
      with_payments do |bank|
        buy
        # Later than "just bought" (Buy::JUST).
        travel 1.hour
        series = weekly_request
        again = PackageLink.create!(coach_profile: daniel, package: @package, payer: lisa)
        assert_equal "You already have this package, and it renews automatically. Once its last hour is booked, S$150 is taken from your card. " \
                     "With \"Renew automatically\" on, it can renew soon: up to S$150 more is taken from your card, as your coming lessons can use all of its credit.",
                     PackageLinks::Page.new(again, lisa, now: Time.current).renews_too_line
        perform_enqueued_jobs(only: RenewPackageJob) { Buy.new(again, lisa, now: Time.current, auto_renew: true, **yes_another(@package, lisa)).call }
        assert_equal [ 15_000 ] * 2, bank.captured.map(&:last)
        perform_enqueued_jobs(only: RenewPackageJob) { Requests::AcceptSeries.new(daniel, series, now: Time.current).call }
        assert_equal [ 15_000 ] * 4, bank.captured.map(&:last)
      end
    end

    test "turning it on with a lesson still owed: the new credit pays that one first, so it is counted" do
      with_payments do |bank|
        lessons(2)
        buy(renews: false)
        lesson(t("2027-02-01 10:00"), 60)
        owed = lesson(t("2026-12-10 10:00"), 60, status: "completed")
        UnpaidCharge.create!(lesson: owed, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
        now_line = Student::Home.new(User.find(lisa.id), now: Time.current).coaches.flat_map(&:renewals).sole.now_line
        assert_equal "Turning this on buys the next package now: S$150 from your card. Then it can renew soon: up to S$150 more is taken from your card, " \
                     "as what you still owe and your coming lessons can use all of its credit.", now_line
        perform_enqueued_jobs(only: RenewPackageJob) { AutoRenew.on(PackagePurchase.where(payer: lisa).sole, lisa, now: Time.current, shown_cents: 15_000) }
        assert_equal [ 15_000 ] * 3, bank.captured.map(&:last)
      end
    end

    test "turning it on with only a distance charge owed, a code paid the rest: credit doesn't pay that, so it isn't counted" do
      with_payments do |bank|
        lessons(2)
        buy(renews: false)
        lesson(t("2027-02-01 10:00"), 60)
        code = PromoCode.create!(code: "FREE100", coach_profile: coach_profiles(:daniel), percent_off: 100)
        owed = lesson(t("2026-12-10 10:00"), 60, status: "completed", promo_code: code, surcharge_cents: 1000)
        UnpaidCharge.create!(lesson: owed, payer: lisa, amount_cents: 1000, reason: "issuer_declined")
        now_line = Student::Home.new(User.find(lisa.id), now: Time.current).coaches.flat_map(&:renewals).sole.now_line
        assert_equal "Turning this on buys the next package now: S$150 from your card.", now_line
        perform_enqueued_jobs(only: RenewPackageJob) { AutoRenew.on(PackagePurchase.where(payer: lisa).sole, lisa, now: Time.current, shown_cents: 15_000) }
        assert_equal [ 15_000 ] * 2, bank.captured.map(&:last)
        assert_equal 1000, UnpaidCharge.owing.sole.amount_cents
      end
    end

    test "turning it on with a lesson HiCoach let half of go: the new credit leaves that one to the card, so it isn't counted" do
      with_payments do |bank|
        lessons(2)
        buy(renews: false)
        lesson(t("2027-02-01 10:00"), 60)
        owed = lesson(t("2026-12-10 10:00"), 60, status: "completed", let_go_cents: 4000)
        UnpaidCharge.create!(lesson: owed, payer: lisa, amount_cents: 4000, reason: "issuer_declined")
        now_line = Student::Home.new(User.find(lisa.id), now: Time.current).coaches.flat_map(&:renewals).sole.now_line
        assert_equal "Turning this on buys the next package now: S$150 from your card.", now_line
        perform_enqueued_jobs(only: RenewPackageJob) { AutoRenew.on(PackagePurchase.where(payer: lisa).sole, lisa, now: Time.current, shown_cents: 15_000) }
        assert_equal [ 15_000 ] * 2, bank.captured.map(&:last)
        assert_equal 4000, UnpaidCharge.owing.sole.amount_cents
      end
    end

    test "nothing is said for lessons of another coach's or sport's, one that is over, or while payments are off" do
      lessons(2, status: "completed")
      with_payments { assert_nil said }
      other = Sport.create!(name: "Padel")
      lessons(2).each { _1.update_columns(sport_id: other.id) }
      with_payments { assert_nil said }
      lessons(2)
      assert_nil said
    end
  end
end
