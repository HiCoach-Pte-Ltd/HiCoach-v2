require "test_helper"

module Requests
  # Asking for lessons holds and charges what the page said the card pays, or nothing (spec, "Charging and credits",
  # "What the screen said the card pays"). Sat 12 Dec 2026, 8:45 am: Daniel teaches tennis at S$80 an hour,
  # and puts it up to S$90 after Lisa's page was read. Sun 13 Dec 9:00 am and Wed 16 Dec 7:00 am are held at once; Sun 3
  # Jan is not. Lisa has no credit unless a test gives her some.
  class BookPriceShownTest < ActiveSupport::TestCase
    SUNDAY = "2026-12-13 09:00".freeze
    WEDNESDAY = "2026-12-16 07:00".freeze
    JANUARY = "2027-01-03 09:00".freeze
    KALLANG = "ChIJkallang01".freeze

    setup do
      travel_to t("2026-12-12 08:45")
      @sport = CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
      CreditBatch.where(payer: lisa).update_all(expires_on: Date.new(2026, 12, 1))
      give_card(lisa)
    end

    def coach = coach_profiles(:daniel)
    def lisa = users(:lisa)
    def dearer = @sport.update!(hourly_rate_cents: 9000)

    def request(*times, **options) = Book.new(lisa, CoachProfile.find(coach.id), times: times.map { t(_1) }, now: Time.current, **options)

    # The page is read, the block changes something, and "Book now" is pressed: refused, with nothing made, held or
    # told. What the page read again says then books, and is what the card pays for the lessons made. Returns the result.
    def changed(*times, from:, to:, **options)
      with_payments do |fake|
        assert_equal from, shown = request(*times, **options).shown_cents
        yield
        refused = assert_no_difference([ "Lesson.count", "RecurringSeries.count", "CardPayment.count", "Notification.count", "PromoCodeUse.count" ]) do
          assert_raises(Refused) { request(*times, **options, shown_cents: shown.to_s).call }
        end
        assert_equal [ "book_price_changed", "The price changed. Check the new price and try again.", 409 ], [ refused.code, refused.message, refused.http_status ]
        assert_empty fake.held

        assert_equal to, now = request(*times, **options).shown_cents
        result = request(*times, **options, shown_cents: now).call
        assert_equal now, result.lessons.sum { Lessons::Payment.new(_1.reload, now: Time.current).card_cents } if result.series.empty?
        return result
      end
    end

    test "one lesson in the next 6 days: nothing is held at a price the page never showed, and the new price books" do
      result = changed(SUNDAY, from: 8000, to: 9000) { dearer }
      assert_equal 9000, result.lessons.sole.card_payments.sole.amount_cents
    end

    test "one held only later is refused too, and so is a price that went down" do
      changed(JANUARY, from: 8000, to: 9000) { dearer }
      changed(WEDNESDAY, from: 9000, to: 7000) { @sport.update!(hourly_rate_cents: 7000) }
    end

    test "several lessons: what they cost together, of any length" do
      result = changed(SUNDAY, WEDNESDAY, JANUARY, length: 30, from: 12_000, to: 13_500) { dearer }
      assert_equal [ 4500 ] * 3, result.lessons.map(&:price_cents)
    end

    test "a custom time" do
      changed(custom: { day: "2026-12-14", starts: "14:00", minutes: "75" }, from: 10_000, to: 11_250) { dearer }
    end

    test "weekly: what each lesson costs, also with several times" do
      result = changed(SUNDAY, WEDNESDAY, repeat: true, from: 8000, to: 9000) { dearer }
      assert_equal [ 9000, 9000 ], result.series.map(&:rate_cents)
    end

    test "weekly with credit or a promo code: the figure is still the price of a lesson neither covers" do
      give_credit(lisa, 120)
      PromoCode.create!(code: "SUMMER10", coach_profile: coach, percent_off: 50, weekly_weeks: 1)
      changed(WEDNESDAY, repeat: true, promo_code: "summer10", from: 8000, to: 9000) { dearer }
    end

    test "with a promo code: the price after it" do
      PromoCode.create!(code: "SUMMER10", coach_profile: coach, percent_off: 50, weekly_weeks: 1)
      result = changed(SUNDAY, WEDNESDAY, promo_code: "summer10", from: 12_000, to: 13_500) { dearer }
      assert_equal [ 4500, 9000 ], result.lessons.flat_map(&:card_payments).map(&:amount_cents)
    end

    test "a group class: the most a place can cost" do
      @sport.update!(class_rates: { "2" => 6000, "3" => 5000 })
      changed(WEDNESDAY, class_size: "3", location_name: "Kallang", from: 8000, to: 9000) { dearer }
    end

    test "credit used elsewhere since: the card isn't held for what the page said credit pays" do
      batch = give_credit(lisa, 90)
      changed(SUNDAY, WEDNESDAY, from: 4000, to: 16_000) { batch.update!(expires_on: Date.new(2026, 12, 1)) }
    end

    # The lesson at Kallang, with the S$10 a trip there costs as the page showed it.
    def at_kallang
      home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
      coach.update!(surcharge_tiers: [ { "km" => 5, "cents" => 1000 } ], trips_start_from: "1 Home Rd", trips_start_place: home)
      ticket = Places::Ticket.for(Places::Suggestion.new(google_place_id: KALLANG, name: "Kallang Tennis Centre", address: nil))
      with_places { with_trips { yield({ place_ticket: ticket, place_charge_cents: "1000" }) } }
    end

    test "a place with a distance charge: the charge is counted in" do
      at_kallang { |place| changed(SUNDAY, **place, from: 9000, to: 10_000) { dearer } }
    end

    test "a distance charge that fell since the page showed it is taken as it is now, as before" do
      at_kallang do |place|
        with_payments do
          shown = request(SUNDAY, **place).shown_cents
          coach.update!(surcharge_tiers: [ { "km" => 5, "cents" => 500 } ])
          assert_equal [ 9000, 8500 ], [ shown, request(SUNDAY, **place, shown_cents: shown).call.lessons.sole.card_payments.sole.amount_cents ]
        end
      end
    end

    test "the rate changes as Book now is pressed: what is compared is what is kept, under the coach's lock" do
      with_payments do |fake|
        # Read between the first look at the rate and the lock.
        GoogleCalendar::BusyNow.stub(:read, ->(*, **) { dearer }) do
          assert_equal "book_price_changed", assert_raises(Refused) { request(SUNDAY, shown_cents: "8000").call }.code
          assert_empty fake.held
          @sport.update!(hourly_rate_cents: 8000)
          assert_equal [ 9000, 9000 ], request(SUNDAY).call.lessons.sole.then { [ _1.rate_cents, _1.card_payments.sole.amount_cents ] }
        end
      end
    end

    test "sent again after its answer was lost, it is answered as the first, whatever the price is now" do
      with_payments do
        first = request(SUNDAY, shown_cents: "8000", again: true).call.lessons
        dearer
        assert_equal first, request(SUNDAY, shown_cents: "8000", again: true).call.lessons
      end
    end

    test "an app build that sends no amount books at the price as it is, as before; anything that isn't the amount is refused" do
      with_payments do
        [ "S$80", { "a" => 1 }, "0" ].each { |odd| assert_equal "book_price_changed", assert_raises(Refused) { request(SUNDAY, shown_cents: odd).call }.code }
        assert_equal 8000, request(SUNDAY, shown_cents: "").call.lessons.sole.rate_cents
        assert_equal 8000, request(WEDNESDAY).call.lessons.sole.rate_cents
      end
    end

    test "while payments are off nothing is compared: no card pays" do
      assert_equal 8000, request(SUNDAY, shown_cents: "7000").call.lessons.sole.rate_cents
    end

    test "with no card yet the card is asked for first, whose page says the amount again" do
      lisa.payment_cards.delete_all
      with_payments { assert_equal "card_needed", assert_raises(Refused) { request(SUNDAY, shown_cents: "7000").call }.code }
    end
  end
end
