require "test_helper"

# A coach's promo code on the app's package screen (spec, "Promo codes", "A coach's code on a package"; slice
# 11, piece 15): the same service and sentences as hicoach.app's /p/CODE. Sat 12 Dec 2026, 8:45 am. Daniel sent
# Lisa his 10 hours of tennis for S$955 and has the code SUMMER, S$40 off, for lessons and packages.
class StudentPackageLinkPromoCodeTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def body = response.parsed_body
  def buy = body.fetch("buy")
  def path(action = nil) = [ "/api/v1/student/package_links/#{@link.display_code}", action ].compact.join("/")

  def headers
    lisa.update!(password: "correct-horse") if lisa.encrypted_password.blank?
    @headers ||= auth(:lisa)
  end

  def read(typed = nil) = get(path, params: { promo_code: typed }.compact, headers: headers)
  def send_buy(params) = post(path("buy"), params: params, headers: headers, as: :json)

  def code(word = "SUMMER", **more)
    PromoCode.create!({ code: word, coach_profile: coach, packages: true, weekly_weeks: 1 }.merge(more))
  end

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    @link = PackageLink.create!(coach_profile: coach, package: @package, payer: lisa)
    give_card(lisa)
  end

  test "the screen has no promo row until this coach has a code running that works on packages" do
    code("LESSONS", packages: false, percent_off: 10)
    PromoCode.create!(code: "HICOACH", percent_off: 10)
    with_payments do
      read
      assert_nil buy.fetch("promo")

      code(amount_off_cents: 4000)
      read
      assert_equal({ "row" => "Promo code", "unset" => "Add", "label" => "Promo code",
                     "hint" => "Type a code Daniel gave you. What it takes off shows before you pay.", "max" => 40,
                     "code" => nil, "line" => nil, "refusal" => nil }, buy["promo"])
      assert_equal [ "Pay S$955", "S$955 is taken from your card now for 10 hours of tennis with Daniel." ], buy.values_at("button", "payment_line")
    end
  end

  test "read with a code typed, the screen says what it takes off and what a renewal costs, and counts nothing" do
    promo = code(amount_off_cents: 4000)
    with_payments do
      read(" summer ")
      assert_response :ok
      assert_equal [ "SUMMER", "This package is S$915 (S$40 off with SUMMER).", nil ], buy["promo"].values_at("code", "line", "refusal")
      assert_equal [ "Pay S$915", "S$915 is taken from your card now for 10 hours of tennis with Daniel.", "Paying with Visa ending 4242" ],
                   buy.values_at("button", "payment_line", "paying_with")
      assert_includes buy["auto_renew"]["hint"], "SUMMER comes off this purchase only, so a renewal costs the full price, S$955 today."
      assert_equal 0, promo.uses.count
      assert_empty PackagePurchase.all
    end
  end

  test "a code that can't be used has its sentence, and the rest of the screen is as without a code" do
    code("LESSONS", packages: false, percent_off: 10)
    code("NINETY", percent_off: 90)
    @package.update!(price_cents: 5000)
    with_payments do
      read("lessons")
      assert_equal [ nil, nil, "LESSONS is for lessons, not packages." ], buy["promo"].values_at("code", "line", "refusal")
      assert_equal [ "Pay S$50", "S$50 is taken from your card now for 10 hours of tennis with Daniel." ], buy.values_at("button", "payment_line")

      read("NINETY")
      assert_equal "NINETY would bring this package under S$5.71, the lowest price a 10-hour package can have, so it can't be used here.",
                   buy["promo"]["refusal"]
    end
  end

  test "buying with a code takes the discounted price, and the bought screen says what the code took off" do
    promo = code(amount_off_cents: 4000)
    with_payments do |fake|
      send_buy(promo_code: "summer", auto_renew: false)
      assert_response :ok
      purchase = PackagePurchase.where(package_link: @link).sole
      assert_equal [ [ purchase.intent_id, 91_500 ] ], fake.captured
      assert_equal [ 91_500, 4000, false, 1 ], [ purchase.charged_cents, purchase.promo_off_cents, purchase.auto_renew, promo.uses.counted.count ]
      assert_equal "bought", body["package_link"]["state"]
      assert_includes body["package_link"]["rows"], { "label" => "Price", "value" => "S$915 (S$40 off with SUMMER)" }
    end
  end

  test "buying with a code that can't be used is refused with its sentence, and nothing is bought" do
    code("LESSONS", packages: false, percent_off: 10)
    with_payments do |fake|
      send_buy(promo_code: "LESSONS")
      assert_response :unprocessable_entity
      assert_equal({ "code" => "promo_code", "message" => "LESSONS is for lessons, not packages." }, body["error"])
      assert_empty fake.captured
      assert_empty PackagePurchase.all
    end
  end

  # Open money point 2.
  test "a 100% code: the screen says nothing is taken, names no card, and buying gives the package with no payment" do
    code("FREE100", percent_off: 100)
    with_payments do |fake|
      read("FREE100")
      assert_equal "This package is S$0 (S$955 off with FREE100).", buy["promo"]["line"]
      assert_equal [ "Get this package", "Nothing is taken from your card.", nil, nil ], buy.values_at("button", "payment_line", "paying_with", "card_url")

      fake.down = true
      send_buy(promo_code: "FREE100")
      assert_response :ok
      assert_equal [ "paid", 0 ], PackagePurchase.where(package_link: @link).sole.attributes.values_at("status", "charged_cents")
      assert_includes body["package_link"]["rows"], { "label" => "Price", "value" => "S$0 (S$955 off with FREE100)" }
    end
  end

  test "when the bank wants to approve it, the hicoach.app page it opens keeps the code" do
    code(amount_off_cents: 4000)
    with_payments do |fake|
      fake.needs_action = true
      send_buy(promo_code: "SUMMER", auto_renew: false)
      assert_response :conflict
      assert_equal [ "card_needs_approval", "https://hicoach.app/p/#{@link.display_code}?approve=1&auto_renew=0&promo_code=SUMMER" ],
                   body["error"].values_at("code", "web_url")
    end
  end
end
