require "test_helper"

# The app's Pay charges the price its button showed, or nothing (spec, "Lesson packages", "A package payment is
# taken once"). The screen gives buy.shown_cents and the app sends it back. Sat 12 Dec 2026, 8:45 am. Daniel sent
# Lisa his 10 hours of tennis for S$955.
class StudentPackageLinkPriceShownTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def body = response.parsed_body
  def path(action = nil) = [ "/api/v1/student/package_links/#{@link.display_code}", action ].compact.join("/")
  def purchases = PackagePurchase.where(package_link: @link)
  def read(query = {}) = get(path, params: query, headers: auth(:lisa))
  def send_buy(params) = post(path("buy"), params: params, headers: auth(:lisa), as: :json)

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    @link = PackageLink.create!(coach_profile: coach, package: @package, payer: lisa)
    PromoCode.create!(code: "SUMMER", coach_profile: coach, packages: true, weekly_weeks: 1, amount_off_cents: 4000)
    give_card(lisa)
  end

  test "the price went up after the screen was read: Pay takes nothing and says so, and the screen read again has the new price" do
    with_payments do |fake|
      read
      shown = body["buy"]["shown_cents"]
      assert_equal [ 95_500, "Pay S$955" ], [ shown, body["buy"]["button"] ]
      @package.update!(price_cents: 150_000)

      send_buy(auto_renew: true, shown_cents: shown)
      assert_response :conflict
      assert_equal({ "code" => "package_price_changed", "message" => "The price changed. Check the new price and try again." }, body["error"])
      assert_empty fake.held
      assert_empty fake.captured
      assert_empty purchases

      read
      assert_equal [ 150_000, "Pay S$1,500" ], body["buy"].values_at("shown_cents", "button")
      send_buy(auto_renew: true, shown_cents: body["buy"]["shown_cents"])
      assert_response :ok
      assert_equal [ [ purchases.sole.intent_id, 150_000 ] ], fake.captured
    end
  end

  test "with a code: shown_cents is the price after the code, and it is what the card pays" do
    with_payments do |fake|
      read(promo_code: "summer")
      assert_equal [ 91_500, "Pay S$915" ], body["buy"].values_at("shown_cents", "button")

      # Sent without the code it was worked out with: refused, not charged the full price.
      send_buy(auto_renew: true, shown_cents: 91_500)
      assert_equal "package_price_changed", body["error"]["code"]
      assert_empty fake.held

      send_buy(auto_renew: true, promo_code: "summer", shown_cents: 91_500)
      assert_response :ok
      assert_equal [ [ purchases.sole.intent_id, 91_500 ] ], fake.captured
    end
  end

  test "a build that doesn't send shown_cents is charged the price as it is now, as before" do
    with_payments do |fake|
      read
      @package.update!(price_cents: 150_000)
      send_buy(auto_renew: true)
      assert_response :ok
      assert_equal [ [ purchases.sole.intent_id, 150_000 ] ], fake.captured
    end
  end
end
