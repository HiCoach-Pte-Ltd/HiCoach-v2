require "test_helper"

# The package page charges the price its button showed, or nothing (spec, "Lesson packages", "A package payment
# is taken once"). Each press sends what a browser would: the fields of the form as the page drew it, read from
# the page before the coach changes the price. Sat 12 Dec 2026, 8:45 am. Daniel sent Lisa his 10 hours of tennis
# for S$955; his code SUMMER takes S$40 off.
class WebPackageLinkPriceShownTest < ActionDispatch::IntegrationTest
  CHANGED = "The price changed. Check the new price and try again.".freeze

  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def path = "/p/#{@link.display_code}"
  def purchases = PackagePurchase.where(package_link: @link)
  def credit = CreditBatch.where(payer: lisa, coach_profile: coach)

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    @link = PackageLink.create!(coach_profile: coach, package: @package, payer: lisa)
    PromoCode.create!(code: "SUMMER", coach_profile: coach, packages: true, weekly_weeks: 1, amount_off_cents: 4000)
    give_card(lisa)
    lisa.update!(password: "correct-horse")
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: path }
  end

  # What a browser sends from the buy box: every field as the page drew it, the tick box only while ticked.
  def form_fields
    css_select("form#buy input[name]").reject { _1["type"] == "checkbox" && !_1["checked"] }.to_h { [ _1["name"], _1["value"].to_s ] }
  end

  def pay_button = css_select("#buy button[type=submit]:not([formaction])").sole.text
  def top_error = css_select(".web-detail > p.web-error[role=alert]").map(&:text)

  # What the script of the bank's step sends to /setup: the button's own data.
  def approve_fields
    button = css_select("#pay-start").sole
    { auto_renew: button["data-auto-renew"], promo_code: button["data-promo-code"], shown_cents: button["data-shown-cents"] }
  end

  test "the price went up after the page was drawn: Pay takes nothing, and the page opens again with why and the new price" do
    with_payments do |fake|
      get path
      assert_equal [ "Pay S$955", "95500" ], [ pay_button, form_fields["shown_cents"] ]
      stale = form_fields
      @package.update!(price_cents: 150_000)

      post "#{path}/buy", params: stale
      assert_redirected_to "#{path}?auto_renew=1"
      assert_empty fake.held
      assert_empty fake.captured
      assert_empty purchases
      follow_redirect!
      assert_equal [ CHANGED ], top_error
      assert_equal [ "Pay S$1,500", "150000" ], [ pay_button, form_fields["shown_cents"] ]

      # Pressed again on the page as it now reads: the price on the button is the price taken.
      post "#{path}/buy", params: form_fields
      assert_equal [ [ purchases.sole.intent_id, 150_000 ] ], fake.captured
    end
  end

  test "with a code applied and the box unticked: nothing is taken, and the page keeps the code and the box" do
    with_payments do |fake|
      get "#{path}?promo_code=SUMMER&auto_renew=0"
      assert_equal [ "Pay S$915", "91500" ], [ pay_button, form_fields["shown_cents"] ]
      stale = form_fields
      @package.update!(price_cents: 150_000)

      post "#{path}/buy", params: stale
      assert_redirected_to "#{path}?auto_renew=0&promo_code=SUMMER"
      assert_empty fake.held
      assert_empty purchases
      follow_redirect!
      assert_equal [ CHANGED ], top_error
      assert_equal [ "Pay S$1,460", "146000", "SUMMER", "0" ], [ pay_button, *form_fields.values_at("shown_cents", "promo_code", "auto_renew") ]

      post "#{path}/buy", params: form_fields
      assert_equal [ [ purchases.sole.intent_id, 146_000 ] ], fake.captured
      assert_not purchases.sole.auto_renew
    end
  end

  test "the bank's step: the form isn't opened at a price the step didn't show, and the page comes back to the step with the new price" do
    with_payments do |fake|
      get path
      fake.needs_action = true
      post "#{path}/buy", params: form_fields
      follow_redirect!
      assert_equal "Your bank wants you to approve this payment. S$955 is taken from your card once you have.",
                   css_select(".web-box-lead").sole.text
      stale = approve_fields
      assert_equal "95500", stale[:shown_cents]
      fake.needs_action = false
      @package.update!(price_cents: 150_000)

      post "#{path}/setup", params: stale, as: :json
      assert_response :unprocessable_entity
      assert_equal({ "error" => CHANGED, "reload" => true }, response.parsed_body)
      assert_empty fake.held
      assert_equal %w[failed], purchases.pluck(:status)

      # The script opens the page again: still at the bank's step, with why and the new price.
      get path
      assert_equal [ CHANGED ], top_error
      assert_equal "Your bank wants you to approve this payment. S$1,500 is taken from your card once you have.",
                   css_select(".web-box-lead").sole.text
      post "#{path}/setup", params: approve_fields, as: :json
      assert_response :ok
      assert_equal 150_000, fake.intent(response.parsed_body["intent_id"]).amount_cents
    end
  end

  # Lisa's credit is gone, and lessons on her card use all of the 10 hours.
  def ten_hours_booked
    CreditBatch.where(payer: lisa).destroy_all
    5.times { |week| create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-14 10:00") + week.weeks, ends_at: t("2026-12-14 12:00") + week.weeks) }
  end
  RENEWS = "What renewing takes from your card has changed, so nothing is bought yet. Check it and press again.".freeze
  AT_ONCE = "With \"Renew automatically\" on, it renews at once: another S$955 is taken from your card, as your coming lessons use all of its credit.".freeze

  test "lessons booked since the page was drawn make it renew at once: Pay takes nothing, and the page says so with the box off" do
    with_payments do |fake|
      get path
      stale = form_fields
      assert_equal "1", stale["auto_renew"]
      ten_hours_booked

      post "#{path}/buy", params: stale
      assert_empty fake.held + fake.captured
      follow_redirect!
      assert_equal [ RENEWS ], top_error
      assert_includes css_select("#buy .web-money").map(&:text), AT_ONCE
      assert_equal "0", form_fields["auto_renew"]

      post "#{path}/buy", params: form_fields.merge("auto_renew" => "1")
      assert_equal [ [ purchases.sole.intent_id, 95_500 ] ], fake.captured
      assert purchases.sole.auto_renew
    end
  end

  test "the same at the bank's step: the form isn't opened, and the step then says what renewing takes" do
    with_payments do |fake|
      get "#{path}?approve=1&auto_renew=1"
      assert_empty css_select("section .web-money").map(&:text) & [ AT_ONCE ]
      fields = -> { css_select("#pay-start").sole.then { |button| approve_fields.merge(shown: button["data-shown"]) } }
      stale = fields.call
      ten_hours_booked

      post "#{path}/setup", params: stale, as: :json
      assert_equal({ "error" => RENEWS, "reload" => true }, response.parsed_body)
      assert_empty fake.held
      get path
      assert_includes css_select("section .web-money").map(&:text), AT_ONCE
      post "#{path}/setup", params: fields.call, as: :json
      assert_response :ok
    end
  end

  test "any other refusal of the bank's step doesn't ask the page to open again" do
    with_payments do
      get "#{path}?approve=1"
      fields = approve_fields
      @package.update!(status: "paused")
      post "#{path}/setup", params: fields, as: :json
      assert_equal({ "error" => Copy.refusal("package_link_closed"), "reload" => false }, response.parsed_body)
    end
  end

  test "on a site with payments off the credit isn't given at a price the page didn't show" do
    get path
    assert_equal [ "Get this package", "95500" ], [ pay_button, form_fields["shown_cents"] ]
    stale = form_fields
    @package.update!(price_cents: 150_000)

    post "#{path}/buy", params: stale
    follow_redirect!
    assert_equal [ CHANGED ], top_error
    assert_empty credit
    assert_includes response.body, "S$1,500"

    post "#{path}/buy", params: form_fields
    follow_redirect!
    assert_includes response.body, "Your package is bought"
    assert_equal 150_000, purchases.sole.price_cents
  end
end
