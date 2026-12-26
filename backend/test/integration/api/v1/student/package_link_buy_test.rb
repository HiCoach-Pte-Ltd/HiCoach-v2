require "test_helper"

# Buying a package the coach sent, in the app (piece A7, server part): the same service and sentences as hicoach.app's
# /p/CODE. Sat 12 Dec 2026, 8:45 am. Daniel sends Lisa, who pays for Chloe, his 10 hours of tennis for S$955. Tom Lee
# is Chloe's father; Marcus Tan is from another family.
class StudentPackageLinkBuyTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def body = response.parsed_body
  def error = body["error"].values_at("code", "message", "web_url")
  def screen = body["package_link"] || body
  def purchases = PackagePurchase.where(package_link: @link)
  def credit(user = lisa) = CreditBatch.where(payer: user, coach_profile: coach)

  def path(action = nil) = [ "/api/v1/student/package_links/#{@link.display_code}", action ].compact.join("/")
  def card_page = "https://hicoach.app/account/card?return_to=/p/#{@link.display_code}"
  def send_buy(params = {}, headers: auth(:lisa)) = post(path("buy"), params: params, headers: headers, as: :json)

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def tom
    @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse").tap do |user|
      ParentLinks.accept(ParentLinks.create(lisa, chloe, now: Time.current), user, now: Time.current)
    end
  end

  def tom_headers
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: lisa, learner: chloe, joined_on: Date.new(2026, 9, 1))
    @package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    @link = PackageLink.create!(coach_profile: coach, package: @package, payer: lisa, learner: chloe)
  end

  test "Lisa reads the package as hicoach.app's page writes it, with the box, what paying does and the button" do
    give_card(lisa)
    # Daniel has a promo code running that works on packages, so the screen has its "Promo code" row.
    PromoCode.create!(code: "SUMMER", coach_profile: coach, amount_off_cents: 4000, packages: true, weekly_weeks: 1)
    with_payments do
      get path, headers: auth(:lisa)
      assert_response :ok
      assert_matches_example "student_package_link.json", body
      assert_equal [ "open", "10 hours of tennis", nil ], body.values_at("state", "title", "intro")
      assert_equal [ [ "Price", "S$955 · S$95.50 an hour" ], [ "Use it by", "11 Dec 2027" ] ],
                   body["rows"].map { _1.values_at("label", "value") }
      assert_equal "It pays for your tennis lessons in person with Daniel, of any length, until it is used up. It can't be used for group classes. " \
                   "Credit you haven't used or booked by 11 Dec 2027 is lost, and it can't be refunded.", body["terms"]
      buy = body["buy"]
      assert_equal [ path("buy"), nil, "Pay S$955", "S$955 is taken from your card now for 10 hours of tennis with Daniel.", "Paying with Visa ending 4242", card_page ],
                   buy.values_at("api_path", "blocked", "button", "payment_line", "paying_with", "card_url")
      assert_equal [ "Renew automatically", true ], buy["auto_renew"].values_at("label", "checked")
      assert_equal "When your last hour is booked, we buy this package again, if Daniel's price is the same or lower. " \
                   "If it has gone up, or the credit then lasts shorter, we ask you first. We tell you when you have 1 hour left. " \
                   "You can turn this off in Your packages.", buy["auto_renew"]["hint"]
      assert_equal [ "https://hicoach.app/p/#{@link.display_code}", "https://hicoach.app/chat/#{coach.slug}", nil ],
                   body.values_at("web_url", "chat_url", "book_button")
    end
  end

  # Joshua, 20 Dec 2026: a package priced as a discount shows the rate's price crossed out and the saving.
  test "a package priced as a discount off Daniel's rate shows the deal in place of the price row" do
    @package.update!(discount_percent: 10, price_cents: 72_000)
    get path, headers: auth(:lisa)
    assert_response :ok
    assert_equal({ "was" => "S$800", "now" => "S$720", "badge" => "10% off", "an_hour" => "S$72 an hour",
                   "line" => "You save S$80 on Daniel's S$80 hourly rate." }, body["deal"])
    assert_equal [ "Use it by" ], body["rows"].map { _1["label"] }

    with_payments do
      give_card(lisa)
      send_buy
      get path, headers: auth(:lisa)
      assert_equal [ "bought", nil ], body.values_at("state", "deal")
    end
  end

  test "Lisa buys with her saved card: taken once, the credit at once; sent again it answers the same and takes nothing more" do
    give_card(lisa)
    with_payments do |fake|
      2.times do
        send_buy
        assert_response :ok
        assert_equal "Daniel has been told. You now have 10 h of tennis credit. It expires on 11 Dec 2027. Another 3 h is kept for your coming lessons.", body["notice"]
        assert_equal [ "bought", "Your package is bought", nil, "Book a lesson with Daniel" ],
                     screen.values_at("state", "title", "buy", "book_button")
      end
      purchase = purchases.sole
      assert_equal [ "paid", 95_500, true ], [ purchase.status, purchase.charged_cents, purchase.auto_renew ]
      assert_equal [ [ purchase.intent_id, 95_500 ] ], fake.captured
      assert_empty fake.held
      assert_equal 600, credit.sole.minutes
      assert_equal 1, Notification.where(user: coach.user, kind: "package_bought").count

      get path, headers: auth(:lisa)
      assert_equal "bought", body["state"]
    end
  end

  test "Lisa still has 7 h of it (M257): Pay asks first and takes nothing, a build that doesn't know the question reads why, and Buy another buys" do
    give_card(lisa)
    with_payments do |fake|
      send_buy({ auto_renew: false })
      bought = purchases.sole
      create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 13:00"))
      travel 1.day
      @link = PackageLink.create!(coach_profile: coach, package: @package, payer: lisa, learner: chloe)

      get path, headers: auth(:lisa)
      assert_equal "You still have 7 h of this package. It expires on 11 Dec 2027. S$955 is taken from your card now for 10 hours of tennis with Daniel.",
                   body["buy"]["payment_line"], "renewing is off, and it says so before the press"

      %w[buy setup].each do |action|
        post path(action), params: { auto_renew: false, shown_cents: 95_500 }, headers: auth(:lisa), as: :json
        assert_response :conflict
        assert_matches_example "student_package_have_some.json", body
        assert_equal [ "package_have_some", "You still have 7 h of this package. It expires on 11 Dec 2027. Nothing has been taken.", nil ], error
        assert_equal [ "Buy another?", "Buy another for S$955", 420, bought.id ],
                     body["error"]["another"].values_at("title", "button", "have_minutes", "latest_purchase")
      end
      [ [ 420 ], { a: 420 }, true, "much" ].each do |unreadable|
        send_buy({ have_minutes: unreadable, latest_purchase: bought.id })
        assert_equal [ 409, "package_have_some" ], [ response.status, error.first ], "#{unreadable.inspect} is no yes"
      end
      [ nil, "none", [ bought.id ], { id: bought.id } ].each do |older|
        send_buy({ have_minutes: 420, latest_purchase: older })
        assert_equal [ 409, "package_have_some" ], [ response.status, error.first ], "a yes about #{older.inspect} is no yes"
      end
      assert_equal [ [ bought.intent_id ], [] ], [ fake.captured.map(&:first), purchases.to_a ]

      send_buy({ auto_renew: false, shown_cents: 95_500, have_minutes: 420, latest_purchase: bought.id })
      assert_response :ok
      assert_equal [ 2, false ], [ fake.captured.size, purchases.sole.auto_renew ]
    end
  end

  test "her bank wants to approve the second one: her yes goes with it, so she isn't asked again" do
    give_card(lisa)
    with_payments do |fake|
      send_buy
      travel 1.day
      @link = PackageLink.create!(coach_profile: coach, package: @package, payer: lisa, learner: chloe)
      fake.needs_action = true
      yes = yes_another(@package, lisa, 600)
      send_buy(yes)
      assert_equal "card_needs_approval", error.first
      assert_includes error.last, "have_minutes=600&latest_purchase=#{yes[:latest_purchase]}"
      post path("setup"), params: yes, headers: auth(:lisa), as: :json
      assert_response :ok
      assert body["session"]
    end
  end

  test "with Renew automatically unchecked the package bought doesn't renew" do
    give_card(lisa)
    with_payments do
      send_buy({ auto_renew: false })
      assert_response :ok
      assert_not purchases.sole.auto_renew
    end
  end

  test "on a site with payments off Lisa gets the credit without paying, once" do
    get path, headers: auth(:lisa)
    assert_equal [ "Get this package", nil, nil, path("buy") ], body["buy"].values_at("button", "paying_with", "card_url", "api_path")
    assert_match(/on this test site you get the credit without paying/, body["buy"]["payment_line"])
    2.times do
      send_buy
      assert_response :ok
      assert_equal "bought", screen["state"]
    end
    assert_equal [ 0 ], purchases.map(&:charged_cents)
    assert_equal 600, credit.sole.minutes
  end

  test "without a card the screen says to add one, and buying is refused with hicoach.app's card page" do
    with_payments do |fake|
      get path, headers: auth(:lisa)
      assert_equal({ "line" => "Packages are paid by card. Nothing is taken when you add your card.", "button" => "Add a card to buy",
                     "web_url" => card_page }, body["buy"]["blocked"])
      assert_equal [ nil, nil ], body["buy"].values_at("paying_with", "card_url")
      assert_nil body["buy"]["api_path"]

      send_buy
      assert_response :conflict
      assert_equal [ "card_needed", "Add a card before you buy.", card_page ], error
      assert_empty purchases
      assert_empty fake.captured
    end
  end

  test "someone with a lesson that isn't paid for pays for it first, on hicoach.app's card page" do
    give_card(lisa)
    old = create_confirmed(learner: :chloe, payer: lisa, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    UnpaidCharge.create!(lesson: old, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
    with_payments do |fake|
      get path, headers: auth(:lisa)
      assert_equal [ "You still have something to pay. Pay it before you buy a package.", "See what's owed", card_page ],
                   body["buy"]["blocked"].values_at("line", "button", "web_url")

      send_buy
      assert_response :conflict
      assert_equal [ "payment_owed", Copy.refusal("package_owed"), card_page ], error
      assert_empty purchases
      assert_empty fake.captured
    end
  end

  test "when the bank wants to approve it, nothing is taken and web_url opens hicoach.app's approval form with the box kept" do
    give_card(lisa)
    with_payments do |fake|
      fake.needs_action = true
      send_buy({ auto_renew: false })
      assert_response :conflict
      assert_matches_example "student_package_needs_approval.json", body
      assert_equal [ "card_needs_approval", "Your bank wants you to approve this payment.",
                     "https://hicoach.app/p/#{@link.display_code}?approve=1&auto_renew=0" ], error
      assert_empty fake.captured
      assert_equal [ "failed" ], purchases.map(&:status)
      assert_empty credit

      # That page, signed in on hicoach.app, opens with the bank's form and the box as it was.
      lisa.update!(password: "correct-horse")
      post "/auth/password", params: { email: lisa.email, password: "correct-horse" }
      get "/p/#{@link.display_code}?approve=1&auto_renew=0"
      assert_select "#pay-start[data-auto-renew='0']", text: "Approve with your bank"
      get "/p/#{@link.display_code}"
      assert_select "#pay-start", count: 0
    end
  end

  # The bank's approval inside the app: Airwallex's screen is given the same payment hicoach.app's form gets.
  def approval = body.dig("error", "approve")

  def refused_by_the_bank(fake, params = {})
    fake.needs_action = true
    send_buy(params)
    assert_equal "card_needs_approval", error.first
    approval
  end

  def send_setup(params = {}, headers: auth(:lisa)) = post(path("setup"), params: params, headers: headers, as: :json)
  def send_pay(intent_id, headers: auth(:lisa)) = post(path("pay"), params: { intent_id: intent_id }, headers: headers, as: :json)

  test "Lisa approves with her bank in the app: the price is held, then taken once, and the credit is hers" do
    give_card(lisa)
    with_payments do |fake|
      step = refused_by_the_bank(fake, { auto_renew: false, shown_cents: 95_500 })
      assert_equal [ "Your bank wants you to approve this payment. S$955 is taken from your card once you have.",
                     "Approve with your bank", path("setup"), path("pay") ], step.values_at("line", "button", "setup_path", "pay_path")

      send_setup({ auto_renew: false, shown_cents: 95_500 })
      assert_response :ok
      assert_matches_example "student_payment_setup.json", body
      session = body["session"]
      assert_equal [ "payment", 95_500, 955.0, false, lisa.reload.airwallex_customer_id ],
                   session.values_at("kind", "amount_cents", "amount", "auto_capture", "customer_id")

      # Airwallex's screen closing is not believed: until the bank has approved, nothing is taken or given.
      send_pay(session["intent_id"])
      assert_response :conflict
      assert_equal [ "payment_not_approved", Copy.refusal("payment_not_approved"), nil ], error
      assert_empty fake.captured
      assert_empty credit

      fake.approve(session["intent_id"])
      2.times do
        send_pay(session["intent_id"])
        assert_response :ok
        assert_equal [ "Daniel has been told. You now have 10 h of tennis credit. It expires on 11 Dec 2027. Another 3 h is kept for your coming lessons.", "bought" ],
                     [ body["notice"], screen["state"] ]
      end
      assert_equal [ [ session["intent_id"], 95_500 ] ], fake.captured
      assert_empty fake.held
      assert_equal 600, credit.sole.minutes
      assert_not @link.reload.purchase.auto_renew
    end
  end

  test "the approval opened twice asks for one payment: the first is let go" do
    give_card(lisa)
    with_payments do |fake|
      refused_by_the_bank(fake)
      send_setup
      first = body.dig("session", "intent_id")
      send_setup
      second = body.dig("session", "intent_id")
      assert_includes fake.released, first
      fake.approve(second)
      send_pay(second)
      assert_response :ok
      assert_equal [ [ second, 95_500 ] ], fake.captured
    end
  end

  test "approved on hicoach.app meanwhile, the app's step answers with the package bought and asks for no payment" do
    give_card(lisa)
    with_payments do |fake|
      refused_by_the_bank(fake)
      send_setup
      intent_id = body.dig("session", "intent_id")
      fake.approve(intent_id)
      Packages::Buy.new(@link, lisa, now: Time.current).finish(intent_id)
      send_setup
      assert_response :ok
      assert_equal [ "bought", nil ], [ screen["state"], body["session"] ]
      assert_equal [ [ intent_id, 95_500 ] ], fake.captured
    end
  end

  test "a price that changed since is refused before the bank is asked, and nothing is started" do
    give_card(lisa)
    with_payments do |fake|
      refused_by_the_bank(fake, { shown_cents: 95_500 })
      @package.update!(price_cents: 99_000)
      assert_no_difference -> { purchases.count } do
        send_setup({ shown_cents: 95_500 })
      end
      assert_response :conflict
      assert_equal "package_price_changed", error.first
      assert_empty fake.held
      assert_empty fake.captured
    end
  end

  test "a promo code sent with the approval takes its amount off the payment the bank is asked for" do
    give_card(lisa)
    PromoCode.create!(code: "SUMMER", coach_profile: coach, amount_off_cents: 4000, packages: true, weekly_weeks: 1)
    with_payments do |fake|
      step = refused_by_the_bank(fake, { promo_code: "summer", shown_cents: 91_500 })
      assert_match(/S\$915 \(S\$40 off with SUMMER\) is taken from your card once you have/, step["line"])
      send_setup({ promo_code: "summer", shown_cents: 91_500 })
      session = body["session"]
      assert_equal 91_500, session["amount_cents"]
      fake.approve(session["intent_id"])
      send_pay(session["intent_id"])
      assert_response :ok
      assert_equal [ [ session["intent_id"], 91_500 ] ], fake.captured
    end
  end

  test "a card from outside Singapore typed into Airwallex's screen is let go and buys nothing" do
    give_card(lisa)
    with_payments do |fake|
      refused_by_the_bank(fake)
      send_setup
      intent_id = body.dig("session", "intent_id")
      fake.approve(intent_id, issuer_country: "US")
      send_pay(intent_id)
      assert_response :conflict
      assert_equal [ "card_not_singapore", Copy.refusal("card_not_singapore"), nil ], error
      assert_includes fake.released, intent_id
      assert_empty fake.captured
      assert_empty credit
    end
  end

  test "Airwallex not answering says so, and Lisa's payment is still hers to finish" do
    give_card(lisa)
    with_payments do |fake|
      refused_by_the_bank(fake)
      send_setup
      intent_id = body.dig("session", "intent_id")
      fake.approve(intent_id)
      fake.down = true
      send_pay(intent_id)
      assert_response :service_unavailable
      assert_equal "card_hold_unavailable", error.first
      fake.down = false
      send_pay(intent_id)
      assert_response :ok
      assert_equal 1, fake.captured.size
    end
  end

  test "nobody else can start or finish Lisa's approval" do
    give_card(lisa)
    with_payments do |fake|
      refused_by_the_bank(fake)
      send_setup
      intent_id = body.dig("session", "intent_id")
      fake.approve(intent_id)
      [ auth(:marcus), auth(:daniel), tom_headers ].each do |headers|
        send_setup({}, headers: headers)
        assert_response :not_found
        send_pay(intent_id, headers: headers)
        assert_response :not_found
      end
      assert_empty fake.captured
      # A link anyone may buy: Marcus can open it, and still can't finish a payment that is Lisa's.
      @link.update!(payer: nil, learner: nil)
      send_pay(intent_id, headers: auth(:marcus))
      assert_equal [ 409, "payment_not_approved" ], [ response.status, error.first ]
      assert_empty fake.captured
    end
  end

  test "someone else buying first, after Lisa's bank approved, lets her hold go at once and takes nothing from her" do
    @link.update!(payer: nil, learner: nil)
    give_card(lisa)
    give_card(users(:marcus))
    with_payments do |fake|
      refused_by_the_bank(fake)
      send_setup
      intent_id = body.dig("session", "intent_id")
      fake.approve(intent_id)
      fake.needs_action = false
      send_buy({}, headers: auth(:marcus))
      assert_response :ok

      send_pay(intent_id)
      assert_equal [ 409, "package_link_closed" ], [ response.status, error.first ]
      assert_includes fake.released, intent_id
      assert_not_includes fake.captured.map(&:first), intent_id
      assert_empty credit
      # Any other payment is still not found: the link isn't hers.
      send_pay("int_unknown")
      assert_response :not_found
    end
  end

  test "the bank's approval is limited to 10 tries a minute for each login" do
    give_card(lisa)
    lisas = auth(:lisa)
    store = ActiveSupport::Cache::MemoryStore.new
    with_payments do
      ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
        10.times { send_pay("int_unknown", headers: lisas) }
        assert_equal "payment_not_approved", error.first
        send_pay("int_unknown", headers: lisas)
        assert_equal [ 429, "slow_down", Copy.refusal("slow_down") ], [ response.status, *error.first(2) ]
      end
    end
  end

  test "a declined card buys nothing and says so; its hold is let go" do
    give_card(lisa)
    with_payments do |fake|
      fake.decline_with = "card_declined"
      send_buy
      assert_response :conflict
      assert_equal [ "package_card_declined", Copy.refusal("package_card_declined"), nil ], error
      purchase = purchases.sole
      assert_equal [ "failed", [ purchase.intent_id ] ], [ purchase.status, fake.released ]
      assert_empty fake.captured
      assert_empty credit
    end
  end

  test "a login HiCoach stopped from booking can't buy" do
    BookingStop.create!(user: lisa, stopped_by: lisa, reason: "Card disputes", stopped_at: t("2026-12-11 10:00"))
    get path, headers: auth(:lisa)
    assert_equal({ "line" => Copy.refusal("account_stopped"), "button" => "Message HiCoach", "web_url" => "https://wa.me/6597375966" },
                 body["buy"]["blocked"])
    send_buy
    assert_response :conflict
    assert_equal [ "account_stopped", Copy.refusal("account_stopped"), nil ], error
    assert_empty purchases
  end

  test "a closed link says so and can't be bought" do
    @package.update!(status: "paused")
    get path, headers: auth(:lisa)
    assert_response :ok
    assert_equal [ "closed", "This link has closed", "Ask Daniel for a new link if you'd like to buy a package.", [], nil, nil ],
                 body.values_at("state", "title", "intro", "rows", "buy", "terms")
    send_buy
    assert_response :conflict
    assert_equal [ "package_link_closed", Copy.refusal("package_link_closed"), nil ], error
    assert_empty purchases
  end

  test "a stranger, the coach and Tom, Chloe's second parent, get not found; nothing is bought" do
    give_card(users(:marcus))
    give_card(tom)
    with_payments do |fake|
      [ auth(:marcus), auth(:daniel), tom_headers ].each do |headers|
        get path, headers: headers
        assert_response :not_found
        send_buy({}, headers: headers)
        assert_response :not_found
        assert_equal "not_found", body.dig("error", "code")
        assert_no_match(/S\$|hours of/, response.body, "nothing of the package")
      end
      get path, headers: tom_headers
      assert_equal "This link is for another account. Daniel sent this package to another HiCoach account. Sign out, then sign in with the account it was sent to.",
                   body.dig("error", "message")
      get "/api/v1/student/package_links/AAAAA-BBBBB", headers: auth(:lisa)
      assert_response :not_found
      assert_equal "That link isn't right. Check it was copied in full, or ask your coach to send it again.", body.dig("error", "message")
      assert_empty purchases
      assert_empty fake.captured
    end
    get path
    assert_response :unauthorized
  end

  # Request limits count in the cache, and tests run with none: this gives the block a real one.
  test "buying is limited to hicoach.app's 10 tries a minute for each login" do
    @package.update!(status: "paused")
    lisas = auth(:lisa)
    store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }) do
      10.times { send_buy({}, headers: lisas) }
      assert_response :conflict
      send_buy({}, headers: lisas)
      assert_response :too_many_requests
      assert_equal "slow_down", body.dig("error", "code")
      get path, headers: lisas
      assert_response :ok
    end
  end

  test "a link for a new student is bought by whoever buys first; then it is not found for anyone else" do
    @link.update!(payer: nil, learner: nil)
    marcus = users(:marcus)
    get path, headers: auth(:marcus)
    assert_equal "open", body["state"]
    send_buy({}, headers: auth(:marcus))
    assert_response :ok
    assert_equal 600, credit(marcus).sole.minutes

    get path, headers: auth(:lisa)
    assert_response :not_found
    assert_equal [ "not_found", "This package has been bought. Sign in with the account that bought it to see the details." ], body["error"].values_at("code", "message")
    send_buy
    assert_response :not_found
    assert_empty credit
  end
end
