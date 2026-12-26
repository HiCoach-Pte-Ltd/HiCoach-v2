require "test_helper"

# "Book now", "Pay S$80 now", a card added for what is owed and "Approve with your bank" in the app hold and take what
# the screen said, or nothing (spec, "Charging and credits", 13). Each screen has a
# shown_cents, which the app sends back as it came. Sat 12 Dec 2026, 8:45 am: Lisa Moh pays for Chloe's lessons.
class StudentAmountShownTest < ActionDispatch::IntegrationTest
  BOOKING = "/api/v1/student/coaches/daniel-reyes/booking".freeze
  CARD = "/api/v1/student/card".freeze
  SUNDAY = "2026-12-13T09:00:00+08:00".freeze
  WEDNESDAY = "2026-12-16T07:00:00+08:00".freeze
  CHANGED = { "code" => "amount_changed", "message" => "The amount to pay changed. Check the new amount and try again." }.freeze
  PRICE_CHANGED = { "code" => "book_price_changed", "message" => "The price changed. Check the new price and try again." }.freeze

  setup do
    travel_to t("2026-12-12 08:45")
    @sport = CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CreditBatch.where(payer: lisa).update_all(expires_on: Date.new(2026, 12, 1))
    give_card(lisa)
    @headers = auth(:lisa)
  end

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def body = response.parsed_body
  def dearer = @sport.update!(hourly_rate_cents: 9000)
  def asked = Lesson.where(payer: lisa, status: "waiting_for_coach", created_via: "student_booking")
  def details(params) = get("#{BOOKING}/details", params: params, headers: @headers).then { body }
  def book(params) = post(BOOKING, params: params, headers: @headers, as: :json)

  def assert_changed(error)
    assert_response :conflict
    assert_equal error, body["error"]
  end

  # Sent with the amount from before, first with no card and again with one saved. Gives what the card step said.
  def assert_nothing_booked_unseen(request, shown, line)
    book(**request, shown_cents: shown)
    asking = body.dig("error", "asking")
    assert_nil asking.fetch("shown_cents")
    assert_equal line, asking["money_line"] if line
    give_card(lisa)
    book(**request, shown_cents: shown)
    assert_changed PRICE_CHANGED
    asking
  end

  def owe(at)
    lesson = create_confirmed(learner: :chloe, payer: lisa, status: "completed", starts_at: t("#{at} 10:00"), ends_at: t("#{at} 11:00"))
    UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
  end

  test "the rate goes up after the details were read: nothing is asked for or held, and the details read again have the price that books" do
    with_payments do |fake|
      assert_nil details({}).fetch("shown_cents")
      shown = details(times: [ SUNDAY, WEDNESDAY ])["shown_cents"]
      assert_equal 16_000, shown
      dearer
      book(times: [ SUNDAY, WEDNESDAY ], shown_cents: shown)
      assert_changed PRICE_CHANGED
      assert_empty asked
      assert_empty fake.held

      now = details(times: [ SUNDAY, WEDNESDAY ])
      assert_equal [ 18_000, "Daniel has to accept first. S$180 is held on your card, not taken. Free to cancel until 24 hours before." ], now.values_at("shown_cents", "money_line")
      book(times: [ SUNDAY, WEDNESDAY ], shown_cents: now["shown_cents"])
      assert_response :ok
      assert_equal [ 9000, 9000 ], asked.flat_map(&:card_payments).map(&:amount_cents)
    end
  end

  test "the weekly question has the price of each lesson, for a yes, and a custom time has its own" do
    with_payments do
      once = details(times: [ SUNDAY, WEDNESDAY ])
      assert_equal [ 16_000, 8000 ], [ once["shown_cents"], once.dig("weekly", "shown_cents") ]
      assert_equal 8000, details(times: [ SUNDAY, WEDNESDAY ], repeat: "true")["shown_cents"]
      custom = { day: "2026-12-14", starts: "14:00", minutes: "75" }
      assert_equal 10_000, details(custom)["shown_cents"]
      dearer

      book(times: [ SUNDAY, WEDNESDAY ], repeat: true, shown_cents: 8000)
      assert_changed PRICE_CHANGED
      book(**custom, shown_cents: 10_000)
      assert_changed PRICE_CHANGED
      assert_empty asked
      assert_empty RecurringSeries.where(payer: lisa, status: "waiting_for_coach")
      book(times: [ SUNDAY, WEDNESDAY ], repeat: true, shown_cents: 9000)
      assert_response :ok
    end
  end

  test "with no card yet, what waits for the card has the amount it says, which is what is sent once the card is saved" do
    lisa.payment_cards.delete_all
    with_payments do
      dearer
      book(times: [ SUNDAY ], shown_cents: 8000)
      asking = body.dig("error", "asking")
      assert_equal [ 9000, "Daniel has to accept first. S$90 is held on your card, not taken. Free to cancel until 24 hours before." ], asking.values_at("shown_cents", "money_line")
      give_card(lisa)
      book(times: [ SUNDAY ], shown_cents: asking["shown_cents"])
      assert_response :ok
    end
  end

  test "with no card yet, a weekly booking whose price went up says the new one before it is sent with it" do
    lisa.payment_cards.delete_all
    with_payments do
      dearer
      book(times: [ SUNDAY ], repeat: true, shown_cents: 8000)
      asking = body.dig("error", "asking")
      assert_equal [ 9000, "S$90 a lesson. Daniel has to accept first. Free to cancel until 24 hours before." ], asking.values_at("shown_cents", "money_line")
      give_card(lisa)
      book(times: [ SUNDAY ], repeat: true, shown_cents: asking["shown_cents"])
      assert_response :ok
    end
  end

  # The card step's line leaves the price out, so the app keeps the amount it had. Wed 23 Dec is too far ahead to hold for.
  { "a weekly class" => { times: [ SUNDAY ], repeat: true }, "a class far ahead" => { times: [ "2026-12-23T07:00:00+08:00" ] } }.each do |what, request|
    test "with no card yet, #{what} says no amount, and the one from before the price went up books nothing" do
      lisa.payment_cards.delete_all
      @sport.update!(class_rates: { "2" => 6000, "3" => 5000 })
      asks_for = { **request, class_size: "3", location_name: "Kallang Tennis Centre" }
      with_payments do
        shown = details(asks_for)["shown_cents"]
        @sport.update!(class_rates: { "2" => 6000, "3" => 7000 }, hourly_rate_cents: 9000)
        assert_nothing_booked_unseen(asks_for, shown, "Daniel has to accept first. Free to cancel until 24 hours before.")
      end
    end
  end

  test "with no card yet, a weekly lesson with a promo code says no amount, as its sentence leaves out the distance charge" do
    lisa.payment_cards.delete_all
    PromoCode.create!(code: "SUMMER10", coach_profile: daniel, percent_off: 50, weekly_weeks: 1)
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    daniel.update!(surcharge_tiers: [ { "km" => 5, "cents" => 2000 } ], trips_start_from: "1 Home Rd", trips_start_place: home)
    weekly = { times: [ SUNDAY ], repeat: true, promo_code: "SUMMER10" }
    with_payments do
      with_places do
        with_trips do
          before = details(weekly)["shown_cents"]
          get "/api/v1/places", params: { q: "kallang tennis", session: "typing-1" }, headers: @headers
          place = { place_ticket: body["suggestions"][0]["ticket"], place_charge_cents: 2000, place_session: "typing-1" }
          asking = assert_nothing_booked_unseen({ **weekly, **place }, before, nil)
          assert_match(/ After that, S\$80 a lesson\./, asking["money_line"])
          book(**weekly, **place, shown_cents: 10_000)
          assert_response :ok
        end
      end
    end
  end

  test "another lesson comes to be owed after the screen was read: Pay now takes nothing, and the screen read again has the new amount" do
    owe("2026-12-10")
    with_payments do |fake|
      get CARD, headers: @headers
      assert_equal [ 8000, "Pay S$80 now" ], [ body["shown_cents"], body.dig("owed", "pay_button") ]
      owe("2026-12-11")
      post "#{CARD}/pay", params: { shown_cents: 8000 }, headers: @headers, as: :json
      assert_changed CHANGED
      assert_empty fake.captured

      get CARD, headers: @headers
      assert_equal [ 16_000, "Pay S$160 now" ], [ body["shown_cents"], body.dig("owed", "pay_button") ]
      2.times do
        post "#{CARD}/pay", params: { shown_cents: 16_000 }, headers: @headers, as: :json
        assert_response :ok
        assert_equal [ 8000, 8000 ], fake.captured.map(&:last)
      end
      assert_equal 0, body.dig("screen", "shown_cents")
    end
  end

  test "a card added on a screen that said nothing is owed takes nothing: it is saved, and the screen says what came since" do
    with_payments do |fake|
      get CARD, headers: @headers
      assert_equal 0, body["shown_cents"]
      post "#{CARD}/setup", headers: @headers
      intent = body.dig("session", "intent_id")
      fake.complete_setup(intent, last4: "1111")
      owe("2026-12-11")

      post CARD, params: { intent_id: intent, shown_cents: 0 }, headers: @headers, as: :json
      assert_changed CHANGED
      assert_empty fake.captured
      get CARD, headers: @headers
      assert_equal [ "Visa ending 1111", 8000 ], [ body.dig("card", "label"), body["shown_cents"] ]
      # The same finish sent with the amount the screen now says: the one card, and it pays.
      post CARD, params: { intent_id: intent, shown_cents: 8000 }, headers: @headers, as: :json
      assert_response :ok
      assert_equal [ 8000 ], fake.captured.map(&:last)
    end
  end

  test "approving with the bank starts no payment for another amount than the screen's" do
    lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    path = "/api/v1/student/payments/lessons/#{lesson.id}"
    with_payments do
      get path, headers: @headers
      assert_equal 8000, body["shown_cents"]
      lesson.update!(surcharge_cents: 1000)
      post "#{path}/setup", params: { shown_cents: 8000 }, headers: @headers, as: :json
      assert_changed CHANGED
      assert_empty lesson.card_payments
      get path, headers: @headers
      assert_equal 9000, body["shown_cents"]
      post "#{path}/setup", params: { shown_cents: 9000 }, headers: @headers, as: :json
      assert_equal 9000, body.dig("session", "amount_cents")
    end
  end

  test "a build that sends no amount books and pays as before" do
    owe("2026-12-10")
    with_payments do |fake|
      post "#{CARD}/pay", headers: @headers, as: :json
      assert_equal [ 8000 ], fake.captured.map(&:last)
      dearer
      book(times: [ SUNDAY ])
      assert_response :ok
    end
  end
end
