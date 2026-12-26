require "test_helper"

# "Your packages" in the app: hicoach.app/home's credit and package lines for each coach, and turning a package's
# auto-renew off and on through Packages::AutoRenew, as the home page does. Sat 12 Dec 2026, 8:45 am: Lisa Moh buys
# Daniel's 10 hours of tennis for S$955 (on a site with payments off she gets the credit without paying). Tom Lee is
# Chloe's father; Marcus Tan is from another family.
class StudentPackagesApiTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  PACKAGES = "/api/v1/student/packages".freeze

  def lisa = users(:lisa)
  def daniel = coach_profiles(:daniel)
  def body = response.parsed_body
  def error = body["error"].values_at("code", "message", "web_url")
  def off_path = "#{PACKAGES}/#{@purchase.id}/auto_renew_off"
  def on_path = "#{PACKAGES}/#{@purchase.id}/auto_renew_on"
  def lisa_headers = @lisa_headers ||= auth(:lisa)
  def packages = body.dig("screen", "coaches", 0, "packages") || body.dig("coaches", 0, "packages")

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  setup do
    travel_to t("2026-12-12 08:45")
    @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    @purchase = buy
  end

  def buy(auto_renew: true)
    Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: @package), lisa, now: Time.current, auto_renew: auto_renew).call
  end

  test "Lisa sees her credit and package with Daniel as hicoach.app's home says them, and Home links to it" do
    get PACKAGES, headers: lisa_headers
    assert_response :ok
    assert_matches_example "student_packages.json", body
    coach = body["coaches"].sole
    assert_equal [ "Your packages", "Daniel Reyes", nil ], [ body["title"], coach["name"], body["none_line"] ]
    assert_equal [ "10 h of credit until 11 Dec 2027" ], coach["credit_lines"]
    assert_equal [ { "id" => @purchase.id, "line" => "Your 10 hours of tennis renews automatically.", "button" => "Turn off",
                     "auto_renew" => true, "renew_now_line" => nil, "shown_cents" => nil, "shown" => nil, "api_path" => off_path, "web_url" => nil } ],
                 coach["packages"]

    get "/api/v1/student/home", headers: lisa_headers
    card = body["coaches"].find { _1["id"] == daniel.id }
    assert_equal({ "label" => "Your packages", "api_path" => PACKAGES }, card["packages"])
  end

  test "the credit that booked lessons hold is said beside what is left to book with" do
    create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:30"))
    get PACKAGES, headers: lisa_headers
    assert_equal [ "8 h 30 min of credit until 11 Dec 2027", "Another 1 h 30 min is kept for your coming lessons." ], body["coaches"].sole["credit_lines"]
  end

  test "the bank took back the package's payment: the credit not used says why it can't be booked, until the bank gives it back" do
    settle = lambda do |status|
      dispute = CardDispute.find_or_initialize_by(airwallex_id: "dst_1")
      dispute.update!(package_purchase: @purchase, amount_cents: 95_500, stage: "CHARGEBACK", status: status, opened_at: Time.current)
      Packages::Chargeback.settle(@purchase.reload, now: Time.current)
      get PACKAGES, headers: lisa_headers
    end
    lines = -> { body["coaches"].map { _1["credit_lines"] } }
    @purchase.update!(charged_cents: 95_500)

    # Home shows no credit then, so its button is the way to the page that says why.
    button = -> { get "/api/v1/student/home", headers: lisa_headers; body["coaches"].map { _1.dig("packages", "label") } }

    settle.call("REQUIRES_RESPONSE")
    assert_equal [ "Your packages" ], button.call
    get PACKAGES, headers: lisa_headers
    assert_equal [ [ "Your 10 h of unused credit can't be booked: your bank took back the payment for the package." ] ], lines.call
    assert_equal [ "No credit left to book with", 1 ], [ body["none_line"], body["next"].size ]
    settle.call("WON")
    assert_equal [ [ "10 h of credit until 11 Dec 2027" ], nil, [] ], [ lines.call.sole, *body.values_at("none_line", "next") ]

    create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:30"))
    settle.call("CHALLENGED")
    assert_equal [ [ "Your 1 h 30 min of credit is on lessons you've booked.",
                     "Your 8 h 30 min of unused credit can't be booked: your bank took back the payment for the package." ] ], lines.call
    travel_to t("2027-12-12 08:45")
    get PACKAGES, headers: auth(:lisa)
    assert_empty body["coaches"], "past its last day it couldn't be booked anyway"
  end

  test "an hour of the package that had come back for 4 weeks counts among the credit that can't be booked" do
    @purchase.update!(charged_cents: 95_500)
    CreditBatch.create!(payer: lisa, coach_profile: daniel, sport: sports(:tennis), minutes: 60, source: Credits::KEPT_SOURCE, kept_from: @purchase,
                        added_at: Time.current, expires_on: 4.weeks.from_now.to_date)
    CardDispute.create!(airwallex_id: "dst_1", package_purchase: @purchase, amount_cents: 95_500, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", opened_at: Time.current)
    Packages::Chargeback.settle(@purchase.reload, now: Time.current)
    get PACKAGES, headers: lisa_headers
    assert_equal [ "Your 11 h of unused credit can't be booked: your bank took back the payment for the package." ], body["coaches"].sole["credit_lines"]

    # Credit from money taken early for a lesson was never a package.
    lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00"))
    @purchase.update!(card_payment: CardPayment.create!(lesson: lesson, payer: lisa, payment_card: give_card(lisa), amount_cents: 95_500, charged_cents: 95_500, status: "credited"))
    get PACKAGES, headers: lisa_headers
    assert_no_match "can't be booked", response.body
  end

  test "Lisa turns it off and on again; each sent twice answers the same and changes nothing more" do
    give_card(lisa)
    2.times do
      post off_path, headers: lisa_headers, as: :json
      assert_response :ok
      assert_equal [ "Your 10 hours of tennis won't renew automatically.", false ], body.values_at("notice", "renewed")
      assert_equal [ "Your 10 hours of tennis doesn't renew automatically.", "Turn on", false, on_path ],
                   packages.sole.values_at("line", "button", "auto_renew", "api_path")
    end
    assert_not @purchase.reload.auto_renew

    assert_enqueued_jobs(1, only: RenewPackageJob) do
      2.times do
        post on_path, headers: lisa_headers, as: :json
        assert_response :ok
        assert_equal "Your 10 hours of tennis renews automatically.", body["notice"]
        assert_equal [ "Turn off", true, off_path ], packages.sole.values_at("button", "auto_renew", "api_path")
      end
    end
    assert @purchase.reload.auto_renew
  end

  test "turned off on a screen read before it renewed: the answer says so, and its switch is the new package's, off" do
    give_card(lisa)
    with_payments do
      perform_enqueued_jobs(only: RenewPackageJob) do
        create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 20:00"))
      end
      renewal = @purchase.reload.renewal
      2.times do
        post off_path, headers: lisa_headers
        assert_response :ok
        assert_equal "Your 10 hours of tennis won't renew again. It had already renewed on Sat 12 Dec: S$955 was charged to your card.", body["notice"]
        assert_equal true, body["renewed"]
        assert_equal [ [ renewal.id, false, "Your 10 hours of tennis doesn't renew automatically." ] ], packages.map { _1.values_at("id", "auto_renew", "line") }
      end

      # hicoach.app says the same.
      renewal.update!(auto_renew: true)
      post "/auth/password", params: { email: lisa.email, password: "correct-horse" }
      post "/account/packages/#{@purchase.id}/auto_renew_off"
      assert_equal [ false, "Your 10 hours of tennis won't renew again. It had already renewed on Sat 12 Dec: S$955 was charged to your card." ],
                   [ renewal.reload.auto_renew, flash[:notice] ]
    end
  end

  test "without a saved card turning it on is refused with hicoach.app's card page, and nothing changes" do
    @purchase.update!(auto_renew: false)
    with_payments do
      get PACKAGES, headers: lisa_headers
      assert_equal [ "Add a card to turn it on", nil, "https://hicoach.app/account/card?return_to=%2Fhome" ],
                   packages.sole.values_at("button", "api_path", "web_url")

      assert_no_enqueued_jobs(only: RenewPackageJob) { post on_path, headers: lisa_headers, as: :json }
      assert_response :conflict
      assert_equal [ "card_needed", "Add a card to turn it on.", "https://hicoach.app/account/card?return_to=%2Fhome" ], error
    end
    assert_not @purchase.reload.auto_renew
  end

  test "with payments off a card is still needed, and there is no card page to open" do
    @purchase.update!(auto_renew: false)
    get PACKAGES, headers: lisa_headers
    assert_equal [ "Add a card to turn it on", nil, nil ], packages.sole.values_at("button", "api_path", "web_url")
    post on_path, headers: lisa_headers, as: :json
    assert_equal [ "card_needed", "Add a card to turn it on.", nil ], error

    give_card(lisa)
    post on_path, headers: lisa_headers, as: :json
    assert_response :ok
    assert @purchase.reload.auto_renew
  end

  test "a package used up renews as soon as it is turned on, once" do
    give_card(lisa)
    @purchase.update!(auto_renew: false)
    # A 10-hour lesson for Chloe on Mon 14 Dec reserves all of it.
    create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-14 08:00"), ends_at: t("2026-12-14 18:00"))
    assert_equal 0, @purchase.credit_batch.reload.left_minutes
    # She is told what turning it on does before she turns it on, at the package's own price.
    with_payments do
      get PACKAGES, headers: lisa_headers
      assert_equal [ "Turn on and pay S$955", "Turning this on buys the next package now: S$955 from your card.", 95_500 ],
                   packages.sole.values_at("button", "renew_now_line", "shown_cents")
    end
    # With payments off turning it on takes nothing, so nothing is said of a card being charged.
    get PACKAGES, headers: lisa_headers
    assert_nil packages.sole["renew_now_line"]

    perform_enqueued_jobs(only: RenewPackageJob) do
      2.times do
        post on_path, headers: lisa_headers, as: :json
        assert_response :ok
        assert_equal "Your 10 hours of tennis renews automatically.", body["notice"]
      end
    end
    renewal = PackagePurchase.find_by!(renewed_from: @purchase)
    assert_equal [ 1, renewal.id ], [ PackagePurchase.where(renewed_from: @purchase).count, packages.sole["id"] ]
  end

  test "turning on buys the next package only for the price the button said, and the notice says it is being bought" do
    give_card(lisa)
    @purchase.update!(auto_renew: false)
    with_payments do
      # Her screen is open with 10 h left; then a lesson takes all of it, and the old "Turn on" is tapped.
      create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-14 08:00"), ends_at: t("2026-12-14 18:00"))
      assert_no_enqueued_jobs(only: RenewPackageJob) do
        [ nil, 95_000, "" ].each do |shown|
          post on_path, params: { shown_cents: shown }, headers: lisa_headers, as: :json
          assert_response :conflict
          assert_equal [ "renew_price_not_shown", "Nothing is bought yet. Turning this on now buys the next package for S$955.", nil ], error
        end
      end
      assert_not @purchase.reload.auto_renew

      # Sent again before the package is bought (a lost answer), it says the same and buys no second one.
      assert_enqueued_jobs(1, only: RenewPackageJob) do
        2.times do
          post on_path, params: { shown_cents: 95_500 }, headers: lisa_headers, as: :json
          assert_response :ok
          assert_equal "Your 10 hours of tennis renews automatically. The next package is being bought now for S$955.", body["notice"]
        end
      end
      # Read again before it is bought, it doesn't promise a later charge as well.
      get PACKAGES, headers: lisa_headers
      assert_equal "Your 10 hours of tennis renews automatically.", packages.sole["line"]
      perform_enqueued_jobs(only: RenewPackageJob)
      assert_equal 95_500, PackagePurchase.paid.find_by!(renewed_from: @purchase).price_cents

      # And once it is bought, nothing says another one is.
      post on_path, headers: lisa_headers, as: :json
      assert_equal "Your 10 hours of tennis renews automatically.", body["notice"]
    end
  end

  test "turning on says nothing of buying while credit is left, a request waits for the coach, or the price went up" do
    give_card(lisa)
    @purchase.update!(auto_renew: false)
    get PACKAGES, headers: lisa_headers
    assert_nil packages.sole["renew_now_line"]

    # Daniel hasn't answered the 10-hour request yet: it renews only once he accepts.
    create_request(learner: :chloe, payer: lisa, starts_at: t("2026-12-14 08:00"), ends_at: t("2026-12-14 18:00"))
    assert_equal 0, @purchase.credit_batch.reload.left_minutes
    get PACKAGES, headers: lisa_headers
    assert_nil packages.sole["renew_now_line"]
    # On, it says what his yes takes: nothing is left to book.
    @purchase.update!(auto_renew: true)
    with_payments { get PACKAGES, headers: lisa_headers }
    assert_match(/All of its credit is booked or asked for: once Daniel accepts what you asked for, S\$955 is taken from your card\.\z/, packages.sole["line"])
    @purchase.update!(auto_renew: false)

    Lesson.where(status: "waiting_for_coach").update_all(status: "confirmed")
    with_payments do
      get PACKAGES, headers: lisa_headers
      assert_equal "Turning this on buys the next package now: S$955 from your card.", packages.sole["renew_now_line"]
      # A higher price is asked about first, by email, not charged.
      @package.update!(price_cents: 99_000)
      get PACKAGES, headers: lisa_headers
      assert_nil packages.sole["renew_now_line"]
    end
  end

  test "a package whose credit has ended has no switch, and can't be turned on" do
    @purchase.update!(auto_renew: false)
    @purchase.credit_batch.update!(expires_on: Date.new(2026, 12, 11))
    # Daniel's booking page takes bookings, so their packages are on offer there.
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    # With no saved card either, she is told what a card wouldn't change.
    post on_path, headers: lisa_headers, as: :json
    assert_equal "package_renew_closed", body.dig("error", "code")
    give_card(lisa)

    get PACKAGES, headers: lisa_headers
    assert_equal [ [], "No credit left to book with" ], [ body["coaches"], body["none_line"] ]
    assert_equal [ { "label" => "Packages with Daniel Reyes", "address" => "/my/coaches/daniel-reyes/packages" } ], body["next"]

    # Nothing to buy from Daniel: booking a lesson with them is the way on.
    @package.update!(status: "paused")
    get PACKAGES, headers: lisa_headers
    assert_equal [ { "label" => "Book a lesson with Daniel", "address" => "/my/coaches/daniel-reyes/book" } ], body["next"]
    post on_path, headers: lisa_headers, as: :json
    assert_response :conflict
    assert_equal [ "package_renew_closed", "This package can't renew automatically any more.", nil ], error
    assert_not @purchase.reload.auto_renew
  end

  test "someone with no coach and no package is sent to Find a coach" do
    newcomer = User.create!(email: "new@example.sg", name: "Nur Aisyah", roles: [ "student" ], password: "correct-horse")
    post "/api/v1/sessions", params: { email: newcomer.email, password: "correct-horse" }, as: :json
    get PACKAGES, headers: bearer(body.fetch("token"))
    assert_equal [ "No packages or credit yet", [ { "label" => "Find a coach", "address" => "/my/find" } ] ],
                 body.values_at("none_line", "next")
  end

  test "Tom, a stranger and the coach don't find Lisa's package, and their screens don't list it" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    ParentLinks.accept(ParentLinks.create(lisa, learners(:chloe), now: Time.current), tom, now: Time.current)
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    tom_headers = bearer(body.fetch("token"))

    [ tom_headers, auth(:marcus), auth(:daniel) ].each do |headers|
      get PACKAGES, headers: headers
      assert_not_includes response.body, @purchase.id
      [ off_path, on_path, "#{PACKAGES}/#{SecureRandom.uuid}/auto_renew_off" ].each do |path|
        post path, headers: headers, as: :json
        assert_response :not_found
        assert_equal [ "not_found", "That package isn't one of yours." ], body["error"].values_at("code", "message")
      end
    end
    assert @purchase.reload.auto_renew
  end

  test "signed out is refused" do
    get PACKAGES
    assert_response :unauthorized
    post off_path, as: :json
    assert_response :unauthorized
    assert @purchase.reload.auto_renew
  end
end
