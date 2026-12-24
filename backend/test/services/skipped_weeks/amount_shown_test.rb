require "test_helper"

module SkippedWeeks
  # Asking for another time for a skipped week holds and charges what the page said, or nothing (spec, "Charging and
  # credits", 13). Sat 12 Dec 2026, 8:45 am: Lisa pays for Chloe's Saturday lessons with Daniel, S$80 each; Daniel's
  # holiday skips Sat 26 Dec. Sun 13 Dec 9:00 am and Wed 16 Dec 7:00 am are held at once; Mon 4 Jan is not.
  class AmountShownTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper

    SUNDAY = "2026-12-13 09:00".freeze
    WEDNESDAY = "2026-12-16 07:00".freeze
    JANUARY = "2027-01-04 07:00".freeze

    setup do
      travel_to t("2026-12-12 08:45")
      CreditBatch.where(payer: lisa).update_all(expires_on: Date.new(2026, 12, 1))
      give_card(lisa)
    end

    def lisa = users(:lisa)
    def chloe = learners(:chloe)
    def series = recurring_series(:chloe_saturdays)
    def coach = coach_profiles(:daniel)
    def dearer = series.update!(rate_cents: 9000)

    def tom
      @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: []).tap do |tom|
        ParentLinks.accept(ParentLinks.create(lisa, chloe, now: Time.current), tom, now: Time.current)
      end
    end

    # The page as it is read now, and what it says for a request whose earliest time is this one.
    def week(user) = SkippedWeeks.for_user(user, now: Time.current).find { _1.starts_at == t("2026-12-26 11:00") }
    def page(user = lisa) = Student::SkippedWeekPage.new(week(user), user, now: Time.current)
    def said(time, user = lisa) = page(user).amounts.select { Time.iso8601(_1.from) <= t(time) }.last

    def ask(*times, user: lisa, shown: nil)
      Ask.new(user, week(user), times: times.map { t(_1) }, now: Time.current, shown_cents: shown).call.lesson
    end

    # The page is read, the block changes something, and "Ask Daniel" is pressed: refused, with nothing asked, held or
    # told. What the page read again says is then asked for, and is what the card pays. Returns the lesson.
    def changed(*times, from:, to:, user: lisa)
      with_payments do |fake|
        assert_equal from, shown = said(times.min, user).shown_cents
        yield
        refused = assert_no_difference([ "Lesson.count", "BookingTime.count", "CardPayment.count", "CreditUse.count", "Notification.count" ]) do
          assert_raises(::Requests::Refused) { ask(*times, user: user, shown: shown.to_s) }
        end
        assert_equal [ "book_price_changed", "The price changed. Check the new price and try again.", 409 ], [ refused.code, refused.message, refused.http_status ]
        assert_empty fake.held

        assert_equal to, now = said(times.min, user).shown_cents
        lesson = ask(*times, user: user, shown: now).reload
        assert_equal now, Lessons::Payment.new(lesson, now: Time.current).card_cents
        return lesson
      end
    end

    test "a time in the next 6 days: nothing is held at a price the page never showed, and the new price is asked for" do
      lesson = changed(SUNDAY, from: 8000, to: 9000) { dearer }
      assert_equal 9000, lesson.card_payments.sole.amount_cents
    end

    test "one held only later is refused too, and so is a price that went down" do
      changed(JANUARY, from: 8000, to: 7000) { series.update!(rate_cents: 7000) }
    end

    test "several times are one lesson, at what its earliest time costs" do
      lesson = changed(JANUARY, WEDNESDAY, from: 8000, to: 9000) { dearer }
      assert_equal [ t(WEDNESDAY), 9000, 2 ], [ lesson.starts_at, lesson.card_payments.sole.amount_cents, lesson.booking_times.count ]
    end

    test "a distance charge and a promo code are counted in" do
      series.update!(promo_code: PromoCode.create!(code: "SUMMER10", coach_profile: coach, percent_off: 50))
      changed(SUNDAY, from: 4000, to: 5000) { series.update!(surcharge_cents: 1000, surcharge_km: 5) }
    end

    test "credit used elsewhere since: the card isn't held for what the page said credit pays" do
      batch = give_credit(lisa, 60)
      with_payments { assert_equal "1 h of your credit is used.", said(SUNDAY).line }
      changed(SUNDAY, from: 0, to: 8000) { batch.update!(expires_on: Date.new(2026, 12, 1)) }
    end

    test "the page says what each time picked holds now, or costs later, on both sides of a price rise" do
      series.update!(next_rate_cents: 9000, next_rate_from: t("2027-01-01 00:00"))
      with_payments do
        assert_equal [ [ "S$80 is held on your card, not taken.", 8000 ], [ "S$80 is paid by card.", 8000 ], [ "S$90 is paid by card.", 9000 ] ],
                     page.amounts.last(3).map { [ _1.line, _1.shown_cents ] }
        today, _, later, dearer = page.amounts.map { Time.iso8601(_1.from) }
        assert_equal page.days.first.slots.first.value, today.in_time_zone.iso8601
        assert_operator later, :>, Time.current + 6.days
        assert_operator dearer, :>=, series.next_rate_from
      end
    end

    # The lesson keeps the price of its earliest time, which is what the page said, whichever time the coach accepts.
    test "times on both sides of a price rise: S$80 for the later one too, for the parent and for the coach" do
      series.update!(next_rate_cents: 9000, next_rate_from: t("2027-01-01 00:00"))
      with_payments do
        lesson = ask(WEDNESDAY, JANUARY, shown: said(WEDNESDAY).shown_cents)
        coach_reads = -> { Coach::LessonCard.call(lesson.reload, money: true, now: Time.current)[:money] }
        before = coach_reads.call
        assert_includes Coach::Requests.new(coach).call(now: Time.current).to_json, before[:line]
        assert_equal 8000, before[:card_cents]

        ::Requests::AcceptBooking.new(coach, lesson, now: Time.current, starts_at: t(JANUARY)).call
        assert_equal t(JANUARY), lesson.reload.starts_at
        assert_equal before, coach_reads.call
        assert_equal [ 8000, [ 8000 ] ], [ Lessons::Payment.new(lesson, now: Time.current).card_cents, lesson.card_payments.map(&:amount_cents) ]
        details = Coach::LessonDetails.new(coach, lesson, now: Time.current).call.to_json
        assert_includes details, "S$80"
        assert_not_includes details, "S$90"
      end
    end

    test "credit for a part and the card for the rest: the page says both" do
      with_payments do
        give_credit(lisa, 30)
        assert_equal [ "30 min of your credit is used. S$40 is held on your card, not taken.", 4000 ], said(SUNDAY).then { [ _1.line, _1.shown_cents ] }
        assert_equal 4000, ask(SUNDAY, shown: 4000).card_payments.sole.amount_cents
      end
    end

    test "a lesson that costs less than the lowest payment says what the card really pays" do
      least = Fees.now.minimum_charge_cents
      series.update!(rate_cents: least - 10)
      with_payments do
        assert_equal least, said(SUNDAY).shown_cents
        assert_equal "#{Copy.money(least)} is held on your card, not taken. HiCoach doesn't allow a payment below #{Copy.money(least)}, " \
                     "so a lesson that costs less takes #{Copy.money(least)} from your card.", said(SUNDAY).line
        assert_equal least, ask(SUNDAY, shown: least).card_payments.sole.amount_cents
      end
    end

    test "a free lesson says nothing and asks" do
      series.update!(rate_cents: 0)
      with_payments do
        assert_equal [ nil, 0 ], said(SUNDAY).then { [ _1.line, _1.shown_cents ] }
        assert_empty ask(SUNDAY, shown: 0).card_payments
      end
    end

    # What credit Lisa has is hers to know: Tom's page says the lesson's price, as before, and that is what is compared.
    test "the other parent: compared with the price their page says, which never tells what credit the payer has" do
      changed(SUNDAY, from: 8000, to: 9000, user: tom) { dearer }
    end

    test "the other parent's page and answer are the same whether or not the payer has credit" do
      with_payments do |fake|
        without = page(tom).amounts
        batch = give_credit(lisa, 60)
        assert_equal without, page(tom).amounts
        assert_equal [ nil, 8000 ], said(SUNDAY, tom).then { [ _1.line, _1.shown_cents ] }
        assert_no_match(/card|credit|package/, page(tom).amounts.map(&:line).join)
        lesson = ask(SUNDAY, user: tom, shown: 8000).reload
        assert_equal [ 60, [] ], [ lesson.reserved_credit_minutes, fake.held ]
        ::Requests::TakeBack.new(lisa, lesson, now: Time.current).call
        batch.update!(expires_on: Date.new(2026, 12, 1))
        assert_equal 8000, ask(SUNDAY, user: tom, shown: 8000).card_payments.sole.amount_cents
      end
    end

    # Lisa's package of 2 hours, S$160, that renews by itself, with so many minutes left.
    def package_with(minutes)
      package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 2, price_cents: 16_000)
      Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), lisa, now: Time.current, auto_renew: true).call
      package.package_purchases.sole.tap { _1.credit_batch.update!(minutes: minutes) }
    end

    test "using the last of a package's credit says it renews and for how much, in the booking page's words, and then it does" do
      with_payments do |fake|
        without = page(tom).amounts
        bought = package_with(60)
        assert_equal "1 h of your credit is used. This uses the last of your package's credit, so it renews once Daniel accepts: " \
                     "S$160 is then taken from your card.", said(SUNDAY).line
        assert_equal without, page(tom).amounts, "the package is Lisa's to know of"
        lesson = ask(SUNDAY, shown: 0)
        fake.captured.clear
        perform_enqueued_jobs { ::Requests::AcceptBooking.new(coach, lesson, now: Time.current).call }
        assert_equal [ bought.id, 16_000 ], PackagePurchase.where.not(id: bought.id).where(payer: lisa).sole.then { [ _1.renewed_from_id, _1.price_cents ] }
      end
    end

    test "a package with an hour left after it says nothing of renewing" do
      with_payments do
        package_with(120)
        assert_equal "1 h of your credit is used.", said(SUNDAY).line
      end
    end

    test "a time already past free cancelling says who pays even if it is cancelled, to both parents" do
      with_payments do
        late = said("2026-12-12 14:00")
        free = page.amounts.second
        assert_equal "S$80 is held on your card, not taken. For a time less than 24 hours away: once Daniel accepts, " \
                     "you pay for the lesson even if you cancel.", late.line
        assert_operator Time.iso8601(free.from), :>=, Time.current + 24.hours
        assert_equal [ 8000, "S$80 is held on your card, not taken." ], [ free.shown_cents, free.line ]

        tomorrow = [ "For a time less than 24 hours away: once Daniel accepts, Lisa pays for the lesson even if you cancel.", nil ]
        assert_equal tomorrow, page(tom).amounts.first(2).map(&:line)
        give_credit(lisa, 60)
        assert_equal tomorrow, page(tom).amounts.first(2).map(&:line), "the same with credit, which isn't theirs to know"
        assert_equal "1 h of your credit is used. For a time less than 24 hours away: once Daniel accepts, you pay for the lesson even if you cancel.",
                     said("2026-12-12 14:00").line

        coach.update!(reschedule_times_limit: 1)
        series.update!(cancellation_night_before_minute: 1200)
        assert_equal "1 h of your credit is used. This lesson is past free cancelling, 8 pm the night before: once Daniel accepts, " \
                     "you pay for it even if you cancel.", said("2026-12-12 14:00").line
        series.update!(rate_cents: 0)
        assert_nil said("2026-12-12 14:00").line, "a free lesson costs nothing to cancel"
      end
    end

    test "the price changes as Ask Daniel is pressed: what is compared is what is kept, under the coach's lock" do
      with_payments do |fake|
        # Read between the first look at the weekly lesson and the lock.
        GoogleCalendar::BusyNow.stub(:read, ->(*, **) { RecurringSeries.where(id: series.id).update_all(rate_cents: 9000) }) do
          assert_equal "book_price_changed", assert_raises(::Requests::Refused) { ask(SUNDAY, shown: "8000") }.code
          assert_empty fake.held
          series.update!(rate_cents: 8000)
          assert_equal [ 9000, 9000 ], ask(SUNDAY).then { [ _1.rate_cents, _1.card_payments.sole.amount_cents ] }
        end
      end
    end

    test "an app build that sends no amount asks as before; anything that isn't the amount is refused" do
      with_payments do
        [ "S$80", { "a" => 1 }, "0" ].each { |odd| assert_equal "book_price_changed", assert_raises(::Requests::Refused) { ask(SUNDAY, shown: odd) }.code }
        assert_equal 8000, ask(SUNDAY, shown: "").rate_cents
      end
    end

    test "sent twice, or for a time that went, that is what is said, not the price" do
      with_payments do
        assert_equal "slot_not_offered", assert_raises(::Requests::Refused) { ask("2026-12-15 03:00", shown: 7000) }.code
        lisas = week(lisa)
        ask(SUNDAY, shown: 8000)
        dearer
        again = Ask.new(lisa, lisas, times: [ t(SUNDAY) ], now: Time.current, shown_cents: 8000)
        assert_equal "week_not_open", assert_raises(::Requests::Refused) { again.call }.code
      end
    end

    test "while payments are off the page gives no amount and nothing is compared: no card pays" do
      assert_empty page.amounts
      assert_equal 8000, ask(SUNDAY, shown: "7000").rate_cents
    end

    # M159: Lisa has no card, and credit with Daniel.
    test "no card is needed when credit pays for all of it, and one is for a part, a distance charge, a code and the other parent" do
      lisa.payment_cards.delete_all
      needs_card = ->(**who) do
        assert_no_difference([ "Lesson.count", "Notification.count" ]) do
          assert_equal "card_needed", assert_raises(::Requests::Refused) { ask(SUNDAY, **who) }.code
        end
      end
      with_payments do |fake|
        give_credit(lisa, 30)
        needs_card.()
        give_credit(lisa, 30)
        needs_card.(user: tom)
        series.update!(surcharge_cents: 1000, surcharge_km: 5)
        needs_card.()
        series.update!(surcharge_cents: 0, surcharge_km: nil, promo_code: coach.promo_codes.create!(code: "SUMMER10", percent_off: 50))
        needs_card.()
        series.update!(promo_code: nil)

        assert_equal 0, shown = said(SUNDAY).shown_cents
        lesson = ask(SUNDAY, shown: shown).reload
        assert_equal [ 60, [], [] ], [ lesson.reserved_credit_minutes, lesson.card_payments.to_a, fake.held ]
      end
    end

    test "credit whose last day ends before the lesson is saved: a card is needed after all, and nothing is asked" do
      lisa.payment_cards.delete_all
      with_payments do
        give_credit(lisa, 60).update!(expires_on: Date.new(2026, 12, 12))
        # Held only later, so nothing else would refuse it.
        asked = Ask.new(lisa, week(lisa), times: [ t(JANUARY) ], now: Time.current)
        travel_to t("2026-12-13 00:01")
        assert_no_difference("Lesson.count") { assert_equal "card_needed", assert_raises(::Requests::Refused) { asked.call }.code }
      end
    end

    test "with no card yet the card is asked for first" do
      lisa.payment_cards.delete_all
      with_payments { assert_equal "card_needed", assert_raises(::Requests::Refused) { ask(SUNDAY, shown: "7000") }.code }
    end
  end
end
