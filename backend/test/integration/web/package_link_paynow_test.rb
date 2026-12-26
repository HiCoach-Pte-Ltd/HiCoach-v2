require "test_helper"

# PayNow in the buy box of hicoach.app/p/CODE (spec, "PayNow at package checkout"): first, with the card under
# it, and only while AIRWALLEX_PAYNOW is on. Daniel sends Lisa his 10 hours of tennis for S$955.
class WebPackageLinkPaynowTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    @link = PackageLink.create!(coach_profile: coach, package: @package, payer: lisa)
  end

  def path = "/p/#{@link.display_code}"

  def sign_in
    lisa.update!(password: "correct-horse")
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: path }
  end

  def buttons = css_select(".web-box .web-button").map { _1.text.squish }

  test "off, the page is as it was, and nothing can be opened" do
    give_card(lisa)
    with_payments do
      sign_in
      get path
      assert_not_includes response.body, "PayNow"
      assert_equal [ "Pay S$955" ], buttons
      post "#{path}/paynow", params: { shown_cents: "95500" }, as: :json
      assert_response :unprocessable_entity
    end
  end

  test "with a saved card: PayNow first, the card under it, and the card a renewal is charged to is named" do
    give_card(lisa)
    with_paynow do
      sign_in
      get path
      assert_equal [ "Pay S$955 with PayNow", "Pay S$955 by card" ], buttons
      assert_select "#auto-renew-hint", /A renewal is charged to Visa ending 4242\./
      assert_select "p", "If you pay by card, S$955 is taken from it now for 10 hours of tennis with Daniel."
    end
  end

  test "with no card it can be bought all the same, and the page says it won't renew" do
    PaymentCard.where(user: lisa).delete_all
    with_paynow do |fake|
      sign_in
      get path
      assert_equal [ "Pay S$955 with PayNow", "Add a card to buy" ], buttons
      assert_select "p", "Paid by PayNow, this package won't renew by itself: that needs a saved card."
      by_card = "A promo code works when you pay by card."
      assert_not_includes response.body, by_card
      PromoCode.create!(code: "SUMMER", coach_profile: coach, packages: true, weekly_weeks: 1, amount_off_cents: 4000)
      get path
      assert_includes response.body, by_card

      post "#{path}/paynow", params: { auto_renew: "1", shown_cents: "95500" }, as: :json
      assert_response :ok
      intent_id = response.parsed_body["intent_id"]
      post "#{path}/pay", params: { intent_id: intent_id }, as: :json
      assert_response :unprocessable_entity
      assert_equal Copy.refusal("paynow_not_in"), response.parsed_body["error"]

      pay_paynow(fake, intent_id)
      post "#{path}/pay", params: { intent_id: intent_id }, as: :json
      assert_response :ok
      assert_equal [ "paid", true, false ], PackagePurchase.find_by!(intent_id: intent_id).values_at(:status, :paynow, :auto_renew)
      get path
      assert_includes response.body, "Your package is bought"
    end
  end

  test "with a promo code the card is the way to pay, and the page says why" do
    give_card(lisa)
    PromoCode.create!(code: "SUMMER", coach_profile: coach, packages: true, weekly_weeks: 1, amount_off_cents: 4000)
    with_paynow do
      sign_in
      get path, params: { promo_code: "SUMMER" }
      assert_equal [ "Apply", "Pay S$915" ], buttons
      assert_select "p", "This package is S$915 (S$40 off with SUMMER). PayNow can't be used with a promo code. Pay by card, or take the " \
                         "code out. S$915 is taken from your card now for 10 hours of tennis with Daniel."
    end
  end

  test "a price that changed opens the page again with the new one" do
    with_paynow do
      sign_in
      post "#{path}/paynow", params: { shown_cents: "90000" }, as: :json
      assert_response :unprocessable_entity
      assert response.parsed_body["reload"]
      get path
      assert_select ".web-error", Copy.refusal("package_price_changed")
    end
  end

  test "Airwallex out of reach says so for PayNow, and signed out is refused" do
    with_paynow do |fake|
      post "#{path}/paynow", as: :json
      assert_response :forbidden
      sign_in
      fake.down = true
      post "#{path}/paynow", params: { shown_cents: "95500" }, as: :json
      assert_response :service_unavailable
      assert_equal Copy.refusal("paynow_unavailable"), response.parsed_body["error"]
    end
  end
end
