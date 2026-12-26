require "test_helper"

# hicoach.app's package page and booking page, open while the coach changes what they say beside the price (Shown). Each
# press sends the fields of the form as the page drew it. Sat 12 Dec 2026, 8:45 am: Daniel's 10 hours of tennis for S$720
# last 26 weeks; his lessons are S$80 an hour and free to cancel until 24 hours before. Lisa is signed in, with a card.
class WebTermsShownPagesTest < ActionDispatch::IntegrationTest
  PAGE = "/daniel-reyes".freeze
  SUNDAY = "2026-12-13T09:00:00+08:00".freeze
  CREDIT_CHANGED = "How long the credit lasts has changed, so nothing is bought yet. Check it and press again.".freeze
  CANCELLING_CHANGED = "How long you can cancel for free has changed, so nothing is booked yet. Check it and press again.".freeze

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 72_000, expiry_weeks: 26)
    @link = PackageLink.create!(coach_profile: daniel, package: @package, payer: lisa)
    CreditBatch.where(payer: lisa).update_all(expires_on: Date.new(2026, 12, 1))
    give_card(lisa)
    lisa.update!(password: "correct-horse")
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/home" }
  end

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def path = "/p/#{@link.display_code}"
  def purchases = PackagePurchase.where(package_link: @link)
  def booked = Lesson.where(payer: lisa, created_via: "student_booking")
  def errors = css_select("p.web-error[role=alert]").map { _1.text.strip }.reject(&:empty?)

  def fields(form)
    css_select("#{form} input[type=hidden][name]").to_h { [ _1["name"], _1["value"].to_s ] }
  end

  test "Buy: nothing is taken, the page opens again with why and the new last day, and pressing there buys" do
    with_payments do |fake|
      get path
      assert_includes response.body, "12 Jun 2027"
      old = fields("form#buy")
      @package.update!(expiry_weeks: 4)

      post "#{path}/buy", params: old
      follow_redirect!
      assert_equal [ CREDIT_CHANGED ], errors
      assert_includes response.body, "9 Jan 2027"
      assert_empty fake.held
      assert_empty purchases

      post "#{path}/buy", params: fields("form#buy")
      assert_equal [ [ purchases.sole.intent_id, 72_000 ] ], fake.captured
      # The first page's press again, its answer lost: bought.
      post "#{path}/buy", params: old
      follow_redirect!
      assert_includes response.body, "Your package is bought"
    end
  end

  test "the bank's form isn't opened for credit that lasts shorter than its step said, and the page opens again" do
    with_payments do |fake|
      fake.needs_action = true
      get path
      post "#{path}/buy", params: fields("form#buy")
      follow_redirect!
      button = css_select("#pay-start").sole
      old = { auto_renew: "0", shown_cents: button["data-shown-cents"], shown: button["data-shown"] }
      @package.update!(expiry_weeks: 4)
      fake.needs_action = false

      post "#{path}/setup", params: old, as: :json
      assert_equal({ "error" => CREDIT_CHANGED, "reload" => true }, response.parsed_body)
      get path
      assert_equal [ CREDIT_CHANGED ], errors
      post "#{path}/setup", params: old.merge(shown: css_select("#pay-start").sole["data-shown"]), as: :json
      assert_response :ok
      assert response.parsed_body["intent_id"]
    end
  end

  test "the PayNow code isn't made for credit that lasts shorter than the page said" do
    with_payments do
      Payments.stub(:paynow?, true) do
        get path
        box = css_select("#paynow").sole
        @package.update!(expiry_weeks: 4)
        post "#{path}/paynow", params: { auto_renew: "0", shown_cents: box["data-shown-cents"], shown: box["data-shown"], latest_purchase: box["data-latest-purchase"] }, as: :json
        assert_equal({ "error" => CREDIT_CHANGED, "reload" => true }, response.parsed_body)
        assert_empty purchases
      end
    end
  end

  test "a page opened before pages sent this buys and books as before" do
    get path
    old = fields("form#buy").except("shown")
    @package.update!(expiry_weeks: 4)
    post "#{path}/buy", params: old
    assert_equal 4, purchases.sole.expiry_weeks

    get PAGE
    daniel.update!(cancellation_window_hours: 72)
    post "#{PAGE}/book", params: { times: [ SUNDAY ] }
    assert_equal 72, booked.sole.cancellation_window_hours
  end

  test "Book now: nothing is booked, the page opens again with the picks, why and the new rule, and pressing there books" do
    [ {}, { repeat: "1" } ].each do |weekly|
      daniel.update!(cancellation_window_hours: 24)
      with_payments do |fake|
        get PAGE
        assert_includes css_select("[data-book-money-line]").text, "Free to cancel until 24 hours before."
        old = { times: [ SUNDAY ], shown: fields("[data-book-form]").fetch("shown"), note: "Backhand", **weekly }
        daniel.update!(cancellation_window_hours: 72)

        assert_no_difference([ "Lesson.count", "RecurringSeries.count" ]) { post "#{PAGE}/book", params: old }
        follow_redirect!
        assert_equal [ CANCELLING_CHANGED ], errors
        assert_includes css_select("[data-book-money-line]").text, "Free to cancel until 72 hours before."
        assert_select "input[name='times[]'][value='#{SUNDAY}'][checked]"
        assert_empty fake.held

        assert_difference(weekly.empty? ? "Lesson.count" : "RecurringSeries.count", 1) do
          post "#{PAGE}/book", params: old.merge(shown: fields("[data-book-form]").fetch("shown"))
        end
        Lesson.where(status: "waiting_for_coach").destroy_all
      end
    end
  end

  test "Book now again after its answer was lost: the lesson it made, whatever changed since" do
    with_payments do
      get PAGE
      old = { times: [ SUNDAY ], shown: fields("[data-book-form]").fetch("shown") }
      post "#{PAGE}/book", params: old
      lesson = booked.sole
      daniel.update!(cancellation_window_hours: 72)
      post "#{PAGE}/book", params: old
      assert_redirected_to "/home/lessons/#{lesson.id}"
      assert_equal 1, booked.count
    end
  end

  test "the card page sends the rules its own words say, and refuses when they change while the card is added" do
    lisa.payment_cards.delete_all
    with_payments do
      get PAGE
      post "#{PAGE}/book", params: { times: [ SUNDAY ], shown: fields("[data-book-form]").fetch("shown") }
      assert_includes response.body, "Free to cancel until 24 hours before."
      sent = css_select("input[type=hidden][name=shown]").sole["value"]
      give_card(lisa)
      daniel.update!(cancellation_window_hours: 72)
      post "#{PAGE}/book", params: { times: [ SUNDAY ], card_added: "1", shown: sent }
      follow_redirect!
      assert_equal [ CANCELLING_CHANGED ], errors
      assert_empty booked
    end
  end
end
