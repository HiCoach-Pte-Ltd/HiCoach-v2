require "test_helper"

# Buying a package and booking a lesson from an app screen that is older than the coach's change (Shown): the press does
# what the screen showed, or nothing, and one more press on the screen read again goes through. Sat 12 Dec 2026, 8:45 am:
# Lisa has a card and no credit. Daniel teaches tennis at S$80 an hour, free to cancel until 24 hours before, and sent her
# 10 hours for S$720 that last 26 weeks.
class StudentTermsShownTest < ActionDispatch::IntegrationTest
  BOOKING = "/api/v1/student/coaches/daniel-reyes/booking".freeze
  CREDIT_CHANGED = "How long the credit lasts has changed, so nothing is bought yet. Check it and press again.".freeze
  CANCELLING_CHANGED = "How long you can cancel for free has changed, so nothing is booked yet. Check it and press again.".freeze
  THURSDAY = "2026-12-17T07:00:00+08:00".freeze

  setup do
    travel_to t("2026-12-12 08:45")
    @sport = CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 72_000, expiry_weeks: 26)
    @link = PackageLink.create!(coach_profile: daniel, package: @package, payer: lisa)
    CreditBatch.where(payer: lisa).update_all(expires_on: Date.new(2026, 12, 1))
    lisa.update!(password: "correct-horse") if lisa.encrypted_password.blank?
    give_card(lisa)
    @headers = auth(:lisa)
  end

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def body = response.parsed_body
  def error = body["error"].values_at("code", "message")
  def purchases = PackagePurchase.where(package_link: @link)
  def booked = Lesson.where(payer: lisa, created_via: "student_booking")

  def package_screen(**query) = get("/api/v1/student/package_links/#{@link.display_code}", params: query, headers: @headers).then { body }
  def use_by = package_screen["rows"].find { _1["label"] == "Use it by" }["value"]

  # Pay as the app sends it from the screen read as buy; the block changes what is sent.
  def pay(buy, action = "buy", **more)
    post "/api/v1/student/package_links/#{@link.display_code}/#{action}", headers: @headers, as: :json,
         params: { auto_renew: false, **buy.slice("shown_cents", "shown", "latest_purchase").symbolize_keys, **more }
    body
  end

  def free_starts = @free_starts ||= get(BOOKING, headers: @headers).then { body["days"] }.flat_map { _1["parts"] }.flat_map { _1["starts"] }
                                                                    .select { _1["free"] }.map { _1["starts_at"] }.select { _1 >= THURSDAY }
  def free_start = free_starts.first

  def details(**query) = get("#{BOOKING}/details", params: { times: [ free_start ], length: 60, **query }, headers: @headers).then { body }

  def book(shown, **more)
    post BOOKING, headers: @headers, as: :json,
         params: { times: [ free_start ], length: 60, repeat: false, **shown.slice("shown_cents", "shown").symbolize_keys, **more }
    body
  end

  test "package: the credit lasts shorter by now, so nothing is taken, and the screen read again buys what it says" do
    with_payments do |fake|
      assert_equal "12 Jun 2027", use_by
      old = package_screen["buy"]
      @package.update!(expiry_weeks: 4)

      pay(old)
      assert_response :conflict
      assert_equal [ "shown_changed", CREDIT_CHANGED ], error
      assert_empty fake.held
      assert_empty purchases

      assert_equal "9 Jan 2027", use_by
      pay(package_screen["buy"])
      assert_response :ok
      assert_equal [ 72_000 ], fake.captured.map(&:last)
      assert_equal Date.new(2027, 1, 9), purchases.sole.credit_batch.expires_on
    end
  end

  test "package: when the price changed with it, both are said" do
    with_payments do
      old = package_screen["buy"]
      @package.update!(expiry_weeks: 4, price_cents: 75_000)
      pay(old)
      assert_equal [ "shown_changed", "The price and how long the credit lasts have changed, so nothing is bought yet. Check them and press again." ], error
    end
  end

  test "package: a screen from yesterday buys, and an older app that sends nothing buys what there is now" do
    with_payments do
      old = package_screen["buy"]
      travel_to t("2026-12-13 08:45")
      pay(old)
      assert_response :ok
      assert_equal Date.new(2027, 6, 13), purchases.sole.credit_batch.expires_on

      @link = PackageLink.create!(coach_profile: daniel, package: Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 5, price_cents: 40_000), payer: lisa)
      old = package_screen["buy"]
      @link.package.update!(expiry_weeks: 4)
      pay(old.except("shown"))
      assert_response :ok
      assert_equal 4, purchases.sole.expiry_weeks
    end
  end

  test "package: sent again after a lost answer, it is bought, whatever changed since" do
    with_payments do |fake|
      old = package_screen["buy"]
      first = pay(old)["notice"]
      @package.update!(expiry_weeks: 4)
      assert_equal first, pay(old)["notice"]
      assert_response :ok
      assert_equal [ 1, 26 ], [ fake.captured.size, purchases.sole.expiry_weeks ]
    end
  end

  test "package: a price held for the old weeks is let go when Pay is pressed on a screen that says the new ones" do
    with_payments do |fake|
      old = package_screen["buy"]
      fake.stub(:capture, ->(*) { raise Payments::Unavailable, "no answer" }) { pay(old) }
      assert_equal "card_hold_unavailable", error.first
      @package.update!(expiry_weeks: 4)
      new = package_screen["buy"]

      pay(new)
      assert_response :ok
      assert_equal %w[failed paid], purchases.order(:created_at).map(&:status)
      assert_equal [ 4, 1 ], [ purchases.paid.sole.expiry_weeks, fake.captured.size ]
    end
  end

  test "package: the old screen pressed again after its price was only held: the hold is let go and nothing is taken" do
    with_payments do |fake|
      old = package_screen["buy"]
      fake.stub(:capture, ->(*) { raise Payments::Unavailable, "no answer" }) { pay(old) }
      @package.update!(expiry_weeks: 4)
      pay(old)
      assert_equal [ "shown_changed", CREDIT_CHANGED ], error
      assert_equal [ [], [], %w[failed] ], [ fake.held, fake.captured, purchases.map(&:status) ]
    end
  end

  test "package: a hold for the new weeks isn't taken for a press on the old screen" do
    with_payments do |fake|
      old = package_screen["buy"]
      @package.update!(expiry_weeks: 4)
      new = package_screen["buy"]
      fake.stub(:capture, ->(*) { raise Payments::Unavailable, "no answer" }) { pay(new) }
      pay(old)
      assert_equal [ "shown_changed", CREDIT_CHANGED ], error
      assert_empty fake.captured
    end
  end

  test "package: the bank's approval is asked for what Pay showed, and once it is open it finishes" do
    with_payments do |fake|
      old = package_screen["buy"]
      fake.needs_action = true
      pay(old)
      assert_equal "card_needs_approval", error.first
      fake.needs_action = false

      intent = pay(old, "setup").dig("session", "intent_id")
      assert_response :ok
      @package.update!(expiry_weeks: 4)
      # The form is done, after Daniel's change: she gets the 26 weeks she approved.
      fake.approve(intent)
      post "/api/v1/student/package_links/#{@link.display_code}/pay", params: { intent_id: intent }, headers: @headers, as: :json
      assert_response :ok
      assert_equal [ 26, 72_000 ], purchases.paid.sole.then { [ _1.expiry_weeks, _1.charged_cents ] }
    end
  end

  test "package: the bank's form isn't opened for credit that lasts shorter than Pay showed" do
    with_payments do |fake|
      old = package_screen["buy"]
      fake.needs_action = true
      pay(old)
      fake.needs_action = false
      @package.update!(expiry_weeks: 4)
      pay(old, "setup")
      assert_equal [ "shown_changed", CREDIT_CHANGED ], error
      assert_empty purchases.where(status: %w[starting paid])
    end
  end

  test "package: also compared while payments are off" do
    old = package_screen["buy"]
    @package.update!(expiry_weeks: 4)
    pay(old)
    assert_equal "shown_changed", error.first
    assert_empty purchases
  end

  test "booking: free cancelling ends sooner by now, so nothing is booked or held, and the details read again book" do
    with_payments do |fake|
      old = details
      assert_match(/Free to cancel until 24 hours before\./, old["money_line"])
      daniel.update!(cancellation_window_hours: 72)

      assert_no_difference([ "Notification.count", "CardPayment.count" ]) { book(old) }
      assert_response :conflict
      assert_equal [ "shown_changed", CANCELLING_CHANGED ], error
      assert_empty booked
      assert_empty fake.held

      new = details
      assert_match(/Free to cancel until 72 hours before\./, new["money_line"])
      book(new)
      assert_response :ok
      assert_equal 72, booked.sole.cancellation_window_hours
    end
  end

  test "booking every week: the same, for the terms the weekly question gave" do
    with_payments do
      old = details
      assert_includes old["weekly"]["lines"], "Each lesson is free to cancel until 24 hours before."
      daniel.update!(cancellation_night_before_minute: 20 * 60)

      weekly = ->(from) { book(from, repeat: true, shown_cents: from["weekly"]["shown_cents"]) }
      weekly.(old)
      assert_equal [ "shown_changed", CANCELLING_CHANGED ], error
      assert_empty RecurringSeries.where(payer: lisa, status: "waiting_for_coach")

      new = details
      assert_includes new["weekly"]["lines"], "Each lesson is free to cancel until 8 pm the night before."
      weekly.(new)
      assert_response :ok
      assert_equal 1200, RecurringSeries.find(body["weekly_request_ids"].sole).cancellation_night_before_minute
    end
  end

  test "booking: the weather rule is compared where the screen says it, and everything that changed is said" do
    with_payments do
      old = details
      daniel.update!(weather_step_minutes: 30)
      assert_equal old["shown"], details["shown"], "neither step is on the screen"

      daniel.update!(weather_step_minutes: WeatherReport::WHOLE_LESSON)
      book(old)
      assert_equal [ "shown_changed", "What counts when weather stops a lesson has changed, so nothing is booked yet. Check it and press again." ], error

      daniel.update!(cancellation_window_hours: 72)
      @sport.update!(hourly_rate_cents: 9000)
      book(old)
      assert_equal "The price, how long you can cancel for free, and what counts when weather stops a lesson have changed, so nothing is booked yet. " \
                   "Check them and press again.", error.last
      assert_empty booked
    end
  end

  test "booking: sent again after a lost answer, it reads as the first, whatever changed since" do
    with_payments do
      old = details
      first = book(old)["lesson_ids"]
      daniel.update!(cancellation_window_hours: 72)
      assert_equal first, book(old)["lesson_ids"]
      assert_response :ok
      assert_equal 24, booked.sole.cancellation_window_hours
    end
  end

  test "booking: an older app that sends nothing books on the coach's terms as they are; also compared with payments off" do
    old = details
    daniel.update!(cancellation_window_hours: 72)
    book(old)
    assert_equal "shown_changed", error.first
    book(old.except("shown"))
    assert_response :ok
    assert_equal 72, booked.sole.cancellation_window_hours
  end

  test "booking with no card yet: what changed is said before the card is asked for" do
    lisa.payment_cards.delete_all
    with_payments do
      old = details
      daniel.update!(cancellation_window_hours: 72)
      book(old)
      assert_equal "shown_changed", error.first
      book(details)
      assert_equal "card_needed", error.first
    end
  end

  test "booking: a distance charge that is now also charged when no trip is made is said before anything is booked" do
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    daniel.update!(surcharge_tiers: [ { "km" => 5, "cents" => 3000 } ], trips_start_from: "1 Home Rd", trips_start_place: home, surcharge_when_no_trip: false)
    with_places do
      with_trips do
        get "/api/v1/places", params: { q: "kallang tennis", session: "typing-1" }, headers: @headers
        ticket = body["suggestions"][0]["ticket"]
        pick = -> { post("#{BOOKING}/place", params: { ticket: ticket, session: "typing-1" }, headers: @headers, as: :json).then { body } }
        old = pick.call
        assert_match(/It isn't charged if the lesson is cancelled\./, old["charge_line"])
        place = { place_ticket: ticket, place_charge_cents: 3000, place_session: "typing-1" }
        daniel.update!(surcharge_when_no_trip: true)

        book(details, **place, place_shown: old["shown"])
        assert_equal [ "book_charge_changed", "Daniel's distance charge for this place is now also charged if you cancel late or the lesson is cancelled " \
                                              "for bad weather, so nothing is booked yet. Pick the place again to see it, then ask." ], error
        assert_empty booked

        new = pick.call
        assert_match(/It is still charged if you cancel late/, new["charge_line"])
        book(details, **place, place_shown: new["shown"])
        assert_response :ok
        # Taken back, it is simply not charged, as a charge that went down is simply taken.
        daniel.update!(surcharge_when_no_trip: false)
        book(details, **place, place_shown: new["shown"], note: "another", times: [ free_starts.last ])
        assert_response :ok
        assert_equal [ true, false ], booked.order(:created_at).map(&:surcharge_when_no_trip)
      end
    end
  end
end
