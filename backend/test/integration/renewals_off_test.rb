require "test_helper"

# What a buyer sees while staff have automatic renewal off (RenewalSwitch, M263), on hicoach.app and in the app. Sat
# 12 Dec 2026, 8:45 am: Daniel sends Lisa his 10 hours of tennis for S$955.
class RenewalsOffPagesTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def purchases = PackagePurchase.where(package_link: @link)
  def path = "/p/#{@link.display_code}"
  def api(action = nil) = [ "/api/v1/student/package_links/#{@link.display_code}", action ].compact.join("/")

  setup do
    travel_to t("2026-12-12 08:45")
    lisa.update!(password: "correct-horse")
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    @link = PackageLink.create!(coach_profile: coach, package: @package, payer: lisa)
    RenewalSwitch.delete_all
  end

  # What the page says, without its scripts.
  def said = css_select("main").sole.then { |main| main.css("script").each(&:remove) && main.text.squish }
  def open_page = post("/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: path })

  test "the coach's packages say whether renewals are on" do
    asked = -> { get("/api/v1/coach/packages", headers: auth(:daniel)) && response.parsed_body.fetch("renewals_on") }
    assert_equal false, asked.call
    RenewalSwitch.create!(reason: "Agreed", started_at: Time.current)
    assert_equal true, asked.call
  end

  test "the web page has no box and no word of renewing, whatever its address says, and what it sends never renews" do
    give_card(lisa)
    with_paynow do
      open_page
      get "#{path}?auto_renew=1"
      assert_select "input[type=checkbox][name=auto_renew]", 0
      assert_select "#buy input[type=hidden][name=auto_renew][value='0']", 1
      assert_no_match(/renew/i, said)
      assert_select "#buy-pay"

      # The page is still open when staff turn it on: this buyer never saw the box.
      RenewalSwitch.create!(reason: "Agreed", started_at: Time.current)
      sent = css_select("#buy input[type=hidden]").to_h { [ _1["name"], _1["value"] ] }
      post "#{path}/buy", params: sent
      assert_equal [ "paid", false ], [ purchases.sole.status, purchases.sole.auto_renew ]
    end
  end

  test "without a saved card the page says nothing of renewing beside PayNow" do
    with_paynow do
      open_page
      get path
      assert_select "a[href*='/account/card']"
      assert_no_match(/renew/i, said)
    end
  end

  test "the app is told not to show the box, and one from before that is told that ticking it changes nothing" do
    give_card(lisa)
    with_payments do
      get api, headers: auth(:lisa)
      buy = response.parsed_body["buy"]
      assert_equal({ "label" => "Renew automatically", "checked" => false, "offered" => false,
                     "hint" => "Packages don't renew automatically at the moment. This one won't, ticked or not." }, buy["auto_renew"])
      assert_no_match(/renew/i, buy["payment_line"])

      post api("buy"), params: { auto_renew: true, shown_cents: buy["shown_cents"], latest_purchase: buy["latest_purchase"] }, headers: auth(:lisa), as: :json
      assert_response :ok
      assert_not purchases.sole.auto_renew

      get "/api/v1/student/packages", headers: auth(:lisa)
      assert_equal [ [] ], response.parsed_body["coaches"].map { _1["packages"] }
    end
  end

  test "home says nothing of renewing for a package bought while it was on, and offers no switch" do
    give_card(lisa)
    with_payments do
      standing = RenewalSwitch.create!(reason: "Agreed", started_at: Time.current)
      Packages::Buy.new(@link, lisa, now: Time.current, auto_renew: true).call
      open_page
      get "/home"
      assert_select ".web-renewal", /renews automatically/
      standing.update!(ended_at: Time.current)
      get "/home"
      assert_select ".web-renewal", 0
      assert_no_match(/renew/i, said)
    end
  end
end
