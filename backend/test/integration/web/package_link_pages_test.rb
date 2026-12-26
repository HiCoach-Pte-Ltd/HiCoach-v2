require "test_helper"

# The student's package link page, hicoach.app/p/CODE (slice 5, piece C; spec, "Payment links",
# "Lesson packages" and "Package money"). Daniel sends Lisa, who pays for Chloe, his package of
# 10 hours of tennis for S$955.
class WebPackageLinkPagesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def sarah = users(:sarah_koh)
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    @package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    @link = PackageLink.create!(coach_profile: coach, package: @package, payer: lisa, learner: learners(:chloe))
  end

  def path = "/p/#{@link.display_code}"

  def sign_in(user = lisa)
    user.update!(password: "correct-horse")
    post "/auth/password", params: { email: user.email, password: "correct-horse", return_to: path }
  end

  def chloes_lesson(starts_at) = create_confirmed(learner: :chloe, payer: lisa, starts_at: starts_at, ends_at: starts_at + 1.hour)
  def credit(user = lisa) = CreditBatch.where(payer: user, coach_profile: coach)
  def purchases = PackagePurchase.where(package_link: @link)

  test "the page shows the package, its price and its last day, asks to sign in, and is kept private" do
    at_sample_time { get path }
    assert_response :ok
    assert_includes response.body, "10 hours of tennis with Daniel Reyes"
    assert_includes response.body, "S$955 · S$95.50 an hour"
    assert_includes response.body, "11 Dec 2027"
    assert_includes response.body, "It pays for your tennis lessons in person with Daniel, of any length, until it is used up. It can&#39;t be used for group classes."
    assert_includes response.body, "Sign in to buy"
    assert_not_includes response.body, "Lisa"
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]

    at_sample_time { get "/p/#{@link.code.downcase}" }
    assert_response :ok
    at_sample_time { get "/p/AAAAA-BBBBB" }
    assert_response :not_found
  end

  test "while HiCoach is closed nothing is bought, and the page comes back with why" do
    give_card(lisa)
    with_payments do
      at_sample_time do
        sign_in
        pause = Pause.create!(reason: "A fault", started_at: Time.current)
        post "#{path}/buy", params: { auto_renew: "0", shown_cents: "95500" }
        assert_redirected_to "#{path}?auto_renew=0"
        follow_redirect!
        assert_equal Paused::LINE, css_select("[role=alert]").sole.text.strip
        assert_empty css_select("main [role=status]"), "said once"
        assert_empty purchases

        pause.update!(ended_at: Time.current)
        get "#{path}?auto_renew=0"
        assert_not css_select("input[type=checkbox][name=auto_renew]").sole.key?("checked")
        post "#{path}/buy", params: { auto_renew: "0", shown_cents: "95500" }
        assert_equal "paid", purchases.sole.status

        # Pressed twice, the second time as HiCoach closed.
        Pause.create!(reason: "A fault", started_at: Time.current)
        post "#{path}/buy", params: { auto_renew: "0", shown_cents: "95500" }
        follow_redirect!
        assert_empty css_select("[role=alert]")
        assert_equal 1, purchases.count
      end
    end
  end

  # The sample data already keeps 3 h of Lisa's credit for lessons to come; each test books 2 h more.
  test "a package that pays for lessons already booked says how much of it went there" do
    at_sample_time do
      2.times { |week| chloes_lesson(t("2026-12-16 16:00") + week.weeks) }
      sign_in
      post "#{path}/buy"
      get path
      assert_includes response.body, "You now have 8 h of tennis credit. It expires on 11 Dec 2027. Another 5 h is kept for your coming lessons."
    end
  end

  test "one the booked lessons take whole never reads as used up" do
    @package.update!(hours: 2, price_cents: 15_000)
    at_sample_time do
      2.times { |week| chloes_lesson(t("2026-12-16 16:00") + week.weeks) }
      sign_in
      post "#{path}/buy"
      get path
      assert_includes response.body, "Daniel has been told. 5 h of tennis credit is kept for your coming lessons."
      assert_not_includes response.body, "has been used"
    end
    travel_to(t("2027-02-01 08:00")) do
      get path
      assert_includes response.body, "All of its credit has been used."
    end
  end

  # Until 26 Dec 2026 each of these said "All of its credit has been used."
  test "credit that no lesson used says why it is gone: the bank took it back, the coach was removed, or its last day passed" do
    said = -> { get path; css_select("main").text.squish }
    at_sample_time do
      sign_in
      post "#{path}/buy"
      purchase = purchases.sole
      purchase.update!(charged_cents: 95_500, intent_id: "int_1")
      dispute = CardDispute.create!(airwallex_id: "dst_1", package_purchase: purchase, amount_cents: 95_500, stage: "CHARGEBACK",
                                    status: "REQUIRES_RESPONSE", opened_at: Time.current)
      Packages::Chargeback.settle(purchase.reload, now: Time.current)
      assert_includes said.call, "Daniel has been told. 3 h of tennis credit is kept for your coming lessons. Your 10 h of unused credit can't be booked: your bank took back the payment for the package."
      dispute.update!(status: "WON")
      Packages::Chargeback.settle(purchase.reload, now: Time.current)
      assert_includes said.call, "You now have 10 h of tennis credit."
    end
    travel_to(t("2027-12-12 08:45")) do
      sign_in
      assert_includes said.call, "Daniel has been told. The 10 h you didn't use expired on 11 Dec."
    end
    travel_to(t("2027-01-05 08:45")) do
      StaffMember.create!(email: "nina@hicoach.app", user: users(:nina), approves_payouts: true)
      Admin::CoachRemovals.remove(coach, reason: "Left Singapore", by: users(:nina), now: Time.current)
      sign_in
      assert_includes said.call, "The 10 h you didn't use can't be booked any more. What goes back to you for it is in Account, under Payments."
      # The bank takes the whole payment after that: it took none of the credit.
      dispute = CardDispute.create!(airwallex_id: "dst_2", package_purchase: purchases.sole, amount_cents: 95_500, stage: "CHARGEBACK",
                                    status: "REQUIRES_RESPONSE", opened_at: Time.current)
      Packages::Chargeback.settle(purchases.sole, now: Time.current)
      assert_equal 0, dispute.reload.credit_minutes
      assert_includes said.call, "The 10 h you didn't use can't be booked any more."
      assert_not_includes said.call, "your bank took back"
    end
  end

  test "credit of a package a promo code made free: nothing goes back for it once the coach is removed, and the page promises nothing" do
    at_sample_time do
      PromoCode.create!(code: "FREE10", coach_profile: coach, percent_off: 100, packages: true)
      sign_in
      post "#{path}/buy", params: { promo_code: "FREE10" }
      assert_equal [ "paid", 0 ], [ purchases.sole.status, purchases.sole.price_cents - purchases.sole.promo_off_cents ]
      StaffMember.create!(email: "nina@hicoach.app", user: users(:nina), approves_payouts: true)
      Admin::CoachRemovals.remove(coach, reason: "Left Singapore", by: users(:nina), now: Time.current)
      assert_empty purchases.sole.card_refunds
      sign_in
      get path
      assert_includes css_select("main").text.squish, "The 10 h you didn't use can't be booked any more."
      assert_not_includes css_select("main").text, "What goes back to you"
    end
  end

  # Joshua, 20 Dec 2026: "make them feel like they are getting a deal by doing strike offs".
  test "a package priced as a discount shows the rate's price crossed out, the price and the saving" do
    @package.update!(discount_percent: 15, price_cents: 68_000)
    at_sample_time { get path }
    assert_response :ok
    assert_select ".web-deal-badge", text: "15% off"
    assert_select ".web-deal-was", text: "Usually S$800"
    assert_select ".web-deal-now", text: "now S$680"
    assert_select ".web-deal-line", text: "You save S$120 on Daniel's S$80 hourly rate."
    assert_not_includes response.body, "S$680 · S$68 an hour"

    @package.update!(discount_percent: nil, price_cents: 68_000)
    at_sample_time { get path }
    assert_select ".web-deal", count: 0
    assert_includes response.body, "S$680 · S$68 an hour"
  end

  test "on a site with payments off Lisa gets the credit without paying, once" do
    at_sample_time do
      sign_in
      get path
      assert_includes response.body, "Get this package"
      assert_includes response.body, "on this test site you get the credit without paying"

      post "#{path}/buy"
      assert_redirected_to path
      get path
      assert_includes response.body, "Your package is bought"
      assert_includes response.body, "Daniel has been told. You now have 10 h of tennis credit. It expires on 11 Dec 2027."
      assert_includes response.body, %(href="/#{coach.slug}")

      # Sent again (a second click): the page she bought it on, with nothing refused.
      post "#{path}/buy"
      assert_redirected_to path
      assert_nil flash[:buy_error]
    end

    purchase = purchases.sole
    assert_equal [ "paid", 0, 0, 10, 95_500, 52, "per_lesson" ],
                 purchase.attributes.values_at("status", "charged_cents", "paid_out_cents", "hours", "price_cents", "expiry_weeks", "payout")
    assert purchase.settled?
    batch = credit.sole
    assert_equal [ 600, Date.new(2027, 12, 11), "package", purchase ], [ batch.minutes, batch.expires_on, batch.source, batch.package_purchase ]
    assert_equal [ lisa, t("2026-12-12 08:45") ], [ @link.reload.claimed_by, @link.claimed_at ]
    assert_empty CoachEarning.where(package_purchase: purchase)
    told = Notification.where(user: coach.user, kind: "package_bought").sole
    assert_equal [ "Lisa Moh", 10, "Tennis", 95_500 ], told.data.values_at("payer_name", "hours", "sport_name", "price_cents")
  end

  test "with payments on, Lisa needs a card before she can buy" do
    with_payments do
      at_sample_time do
        sign_in
        get path
        assert_includes response.body, "Add a card to buy"
        assert_includes response.body, %(href="/account/card?return_to=#{path}")
        assert_not_includes response.body, "Pay S$955"

        post "#{path}/buy"
        assert_redirected_to path
      end
      assert_equal "Add a card before you buy.", flash[:buy_error]
      assert_empty purchases
      assert_empty credit
    end
  end

  test "one click takes the price from Lisa's saved card and gives the credit at once" do
    give_card(lisa)
    with_payments do |fake|
      at_sample_time do
        sign_in
        get path
        assert_includes response.body, "Paying with Visa ending 4242"
        assert_includes response.body, "Pay S$955"
        assert_includes response.body, "S$955 is taken from your card now for 10 hours of tennis with Daniel."

        post "#{path}/buy"
        assert_redirected_to path
        get path
        assert_includes response.body, "Your package is bought"
      end

      purchase = purchases.sole
      assert_equal [ "paid", 95_500, 0 ], [ purchase.status, purchase.charged_cents, purchase.paid_out_cents ]
      assert_not purchase.settled?
      assert_equal [ [ purchase.intent_id, 95_500 ] ], fake.captured
      assert_equal 600, credit.sole.minutes
      # Paid per lesson: nothing reaches the wallet until the credit is used.
      assert_empty CoachEarning.where(package_purchase: purchase)
    end
  end

  test "Renew automatically is checked; Lisa can uncheck it when she buys, and turn it off later on her home page" do
    give_card(lisa)
    with_payments do
      at_sample_time do
        sign_in
        get path
        assert_select "input[type=checkbox][name=auto_renew][checked]"
        assert_includes response.body, "Your home page says when you have 1 hour left, and you can turn this off there."

        post "#{path}/buy", params: { auto_renew: "0" }
        assert_not purchases.sole.auto_renew

        # A second package an hour later, bought with the box left checked. The two are told apart
        # by when each was bought.
        travel 1.hour
        @link = PackageLink.create!(coach_profile: coach, package: @link.package)
        post "#{path}/buy", params: { auto_renew: "1", **yes_another(@link.package, lisa, "600") }
        renewing = purchases.sole
        assert renewing.auto_renew

        get "/home"
        assert_includes response.body, "Your 10 hours of tennis bought Sat 12 Dec, 8:45 am doesn&#39;t renew automatically."
        assert_includes response.body, "Your 10 hours of tennis bought Sat 12 Dec, 9:45 am renews automatically."
        # Each "Turn off", "Book" and "Message" says which package or coach it is about to a screen reader.
        assert_select "button[aria-describedby='renewal-#{renewing.id}']", "Turn off"
        assert_select "#renewal-#{renewing.id}", 1
        assert_select "a[aria-describedby='home-coach-0']", 2
        assert_select "#home-coach-0", "Daniel Reyes"
        post "/account/packages/#{renewing.id}/auto_renew_off"
        assert_redirected_to "/home"
        assert_not renewing.reload.auto_renew
        follow_redirect!
        assert_includes response.body, "Your 10 hours of tennis won&#39;t renew automatically."
        assert_not_includes response.body, "renews automatically."
      end
    end
  end

  # Lisa bought it a day ago, renewing off, and has all 10 hours left. Daniel sends it again.
  def bought_yesterday
    give_card(lisa)
    sign_in
    post "#{path}/buy", params: { auto_renew: "0" }
    travel 1.day
    @link = PackageLink.create!(coach_profile: coach, package: @package, payer: lisa)
  end

  def yes = { have_minutes: "600", latest_purchase: PackagePurchase.paid.find_by!(payer: lisa, package: @package).id }

  HAS_10 = "You still have 10 h of this package. It expires on 11 Dec 2027.".freeze

  test "with credit of it left Pay asks first, keeping the box and the code, and Buy another takes the price (M257)" do
    PromoCode.create!(code: "SUMMER", coach_profile: coach, amount_off_cents: 4000, packages: true, weekly_weeks: 1)
    with_payments do |fake|
      at_sample_time do
        bought_yesterday
        get path
        assert_select "#buy .web-money", HAS_10
        assert_select "#buy-pay", "Pay S$955"
        assert_select "input[name=have_minutes]", 0
        assert_select "input[name=latest_purchase][value='#{yes[:latest_purchase]}']"

        post "#{path}/buy", params: { auto_renew: "0", promo_code: "SUMMER", shown_cents: "91500" }
        assert_redirected_to "#{path}#buy"
        follow_redirect!
        assert_select "#buy [role=alert]", /Buy another\?\s+#{HAS_10} Nothing has been taken\./
        assert_select "#buy .web-money", { text: HAS_10, count: 0 }, "said once"
        assert_select "#buy-pay", "Buy another for S$915"
        assert_select "input[name=auto_renew][type=checkbox]:not([checked])"
        assert_select "input[name=promo_code][value=SUMMER]"
        assert_select "input[name=have_minutes][value='600']"
        assert_select "#buy a.web-keep", "Not now"
        assert_equal 1, fake.captured.size

        post "#{path}/buy", params: { auto_renew: "0", promo_code: "SUMMER", shown_cents: "91500", **yes }
        assert_redirected_to path
        assert_equal [ 95_500, 91_500 ], fake.captured.map(&:last)
      end
    end
  end

  test "she bought it minutes ago and presses Pay on a page just opened: it asks in those words, and Buy another buys at once" do
    with_paynow do |fake|
      at_sample_time do
        bought_yesterday
        travel_to PackagePurchase.paid.sole.paid_at + 2.minutes
        post "#{path}/buy", params: { auto_renew: "0", latest_purchase: yes[:latest_purchase] }
        assert_redirected_to "#{path}#buy"
        follow_redirect!
        assert_select "#buy [role=alert]", /Buy another\?\s+You just bought this package, at .*, and you have 10 h of it left\. Are you sure you want to buy another\? Nothing has been taken\./
        assert_select "#buy a.web-keep", "Not now"
        form = %w[have_minutes latest_purchase].index_with { |name| css_select("#buy input[name=#{name}]").sole["value"] }
        assert_equal 1, fake.captured.size

        post "#{path}/buy", params: { auto_renew: "0", **form }
        assert_redirected_to path
        assert_equal 2, fake.captured.size
      end
    end
  end

  test "a page left open since before she bought it asks first when her lessons use all of it, and the page then buys (M258)" do
    with_paynow do |fake|
      at_sample_time do
        sign_in
        get path
        old = css_select("#paynow").sole["data-latest-purchase"]
        bought_yesterday
        create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00"))
        CreditBatch.where(payer: lisa).sole.update!(minutes: 60)

        post "#{path}/paynow", params: { auto_renew: "0", latest_purchase: old }, as: :json
        assert response.parsed_body["reload"]
        post "#{path}/buy", params: { auto_renew: "0", latest_purchase: old }
        assert_redirected_to "#{path}#buy"
        follow_redirect!
        assert_select "#buy [role=alert]", /Buy another\?\s+You bought this package on .*, and lessons you have booked use all of its credit\. Nothing has been taken\./
        assert_select "#buy-pay", "Buy another for S$955 by card"
        form = %w[have_minutes latest_purchase].index_with { |name| css_select("#buy input[name=#{name}]").sole["value"] }
        assert_equal 1, fake.captured.size

        said = "You bought this package on"
        assert_equal 1, response.body.scan(said).size, "only the question says it"
        CreditBatch.where(payer: lisa).sole.package_purchase.update!(paid_at: 2.hours.ago)
        get path
        assert_select "#buy-pay", "Pay S$955 by card", "opened again, it asks nothing"
        assert_select "#buy .web-money", /\AYou bought this package at .*, and lessons you have booked use all of its credit\.\z/
        PaymentCard.update_all(status: "disabled")
        get path
        assert_select ".web-box .web-money", { text: /\AYou bought this package at/, count: 1 }, "with no card, above PayNow"
        bought = CreditBatch.where(payer: lisa).sole.package_purchase
        bought.update!(paid_at: 25.hours.ago)
        get path
        assert_select ".web-box .web-money", { text: /You bought this package/, count: 0 }, "a day later it is no news"
        bought.update!(paid_at: 2.hours.ago)
        PaymentCard.update_all(status: "active")
        post "#{path}/buy", params: { auto_renew: "0", **form }
        assert_redirected_to path
        assert_equal 2, fake.captured.size
      end
    end
  end

  test "Pay with PayNow asks the same way: the page opens again with the question, and its button carries the yes" do
    with_paynow do |fake|
      at_sample_time do
        bought_yesterday
        post "#{path}/paynow", params: { auto_renew: "0" }, as: :json
        assert_response :unprocessable_entity
        assert response.parsed_body["reload"]
        get path
        assert_select "#buy [role=alert]", /Buy another\?/
        assert_select "#paynow[data-have-minutes='600'][data-latest-purchase='#{yes[:latest_purchase]}'] #paynow-start", "Buy another for S$955 with PayNow"
        assert_select "#buy-pay", "Buy another for S$955 by card"
        post "#{path}/paynow", params: { auto_renew: "0", **yes }, as: :json
        assert_response :ok

        # With no card saved the question stands above PayNow too.
        PaymentCard.update_all(status: "disabled")
        post "#{path}/paynow", params: { auto_renew: "0" }, as: :json
        get path
        assert_select ".web-box [role=alert]", /Buy another\?/
        assert_select ".web-box a.web-keep[href$='auto_renew=0']:not([hidden])", "Not now"
        get "#{path}?auto_renew=0"
        assert_select ".web-box [role=alert]:not([hidden])", 0, "opened again, it only offers the package"
        assert_select ".web-box a.web-keep:not([hidden])", 0
        assert_equal 1, fake.captured.size
      end
    end
  end

  test "her bank wants to approve the second one: the form carries her yes, and without it the page asks" do
    with_payments do |fake|
      at_sample_time do
        bought_yesterday
        fake.needs_action = true
        post "#{path}/buy", params: { auto_renew: "0", **yes }
        follow_redirect!
        assert_select "#pay-start[data-have-minutes='600'][data-latest-purchase='#{yes[:latest_purchase]}']"
        get "#{path}?#{{ approve: 1, **yes }.to_query}"
        assert_select "#pay-start[data-have-minutes='600'][data-latest-purchase='#{yes[:latest_purchase]}']"
        post "#{path}/setup", params: yes, as: :json
        assert_response :ok
        post "#{path}/setup", params: {}, as: :json
        assert response.parsed_body["reload"]
        get path
        assert_select "#buy-pay", "Buy another for S$955"
        assert_select "#pay-start", 0
      end
    end
  end

  test "an unchecked box is kept when the bank asks Lisa to approve the payment" do
    give_card(lisa)
    with_payments do |fake|
      fake.needs_action = true
      at_sample_time do
        sign_in
        post "#{path}/buy", params: { auto_renew: "0" }
        get path
        assert_select "#pay-start[data-auto-renew='0']"
        assert_select "#pay-not-now[href='#{path}?auto_renew=0']", text: "Not now"
        # The step is the first thing under the coach's name, so she sees it without scrolling.
        assert_equal "Approve with your bank", css_select(".web-detail > *").first["aria-label"]
        assert_select "#buy", count: 0
        post "#{path}/setup", params: { auto_renew: "0" }, as: :json
        assert_not PackagePurchase.find_by!(intent_id: response.parsed_body["intent_id"]).auto_renew
      end
    end
  end

  test "with Apple Pay on, approving a package's payment offers it too, and still only holds the price" do
    give_card(lisa)
    ENV["AIRWALLEX_APPLE_PAY"] = "1"
    with_payments do |fake|
      fake.needs_action = true
      at_sample_time do
        sign_in
        post "#{path}/buy"
        get path
      end
    end
    assert_includes response.body, 'methods: ["applepay", "card"]'
    assert_includes response.body, '"totalPriceType":"final","buttonType":"pay"}, autoCapture: false'
  ensure
    ENV.delete("AIRWALLEX_APPLE_PAY")
  end

  test "with Google Pay on, approving a package's payment offers it too, and still only holds the price" do
    give_card(lisa)
    ENV["AIRWALLEX_GOOGLE_PAY"] = "1"
    with_payments do |fake|
      fake.needs_action = true
      at_sample_time do
        sign_in
        post "#{path}/buy"
        get path
      end
    end
    assert_includes response.body, 'methods: ["googlepay", "card"]'
    assert_includes response.body, '"totalPriceStatus":"FINAL","buttonType":"pay"}, autoCapture: false'
  ensure
    ENV.delete("AIRWALLEX_GOOGLE_PAY")
  end

  test "a package bought before auto-renew existed starts off, and Lisa can turn it on from her home page" do
    with_payments do
      at_sample_time do
        sign_in
        give_card(lisa)
        post "#{path}/buy", params: { auto_renew: "1" }
        older = purchases.sole
        older.update!(auto_renew: false)

        get "/home"
        assert_includes response.body, "Your 10 hours of tennis doesn&#39;t renew automatically."
        assert_enqueued_with(job: RenewPackageJob, args: [ older.id ]) do
          post "/account/packages/#{older.id}/auto_renew_on"
        end
        assert older.reload.auto_renew
        follow_redirect!
        assert_includes response.body, "Your 10 hours of tennis renews automatically."

        # Sent again (an old page, a second tap) it says the same and asks for no second renewal.
        assert_no_enqueued_jobs(only: RenewPackageJob) { post "/account/packages/#{older.id}/auto_renew_on" }
        follow_redirect!
        assert_select "p.web-notice", text: "Your 10 hours of tennis renews automatically."

        # Without a saved card she is sent to add one, and turning it on does nothing.
        older.update!(auto_renew: false)
        lisa.payment_cards.each { _1.update!(expiry_year: 2025) }
        get "/home"
        assert_select "a[href='/account/card']", text: "Add a card to turn it on"
        post "/account/packages/#{older.id}/auto_renew_on"
        assert_not older.reload.auto_renew

        # A package the coach paused can't renew, so there is no switch.
        @package.update!(status: "paused")
        get "/home"
        assert_not_includes response.body, "renew automatically"
      end
    end
  end

  test "turning on a used-up package says on the button what it takes now, and takes nothing the button didn't say" do
    with_payments do
      at_sample_time do
        sign_in
        give_card(lisa)
        post "#{path}/buy", params: { auto_renew: "1" }
        purchase = purchases.sole
        purchase.update!(auto_renew: false)
        turn_on = "/account/packages/#{purchase.id}/auto_renew_on"
        get "/home"
        assert_select "form[action='#{turn_on}'] button", text: "Turn on"

        # The credit is used up after she opened the page: her tap buys nothing, and home says the price.
        create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-14 08:00"), ends_at: t("2026-12-14 18:00"))
        assert_no_enqueued_jobs(only: RenewPackageJob) { post turn_on }
        assert_not purchase.reload.auto_renew
        follow_redirect!
        assert_select ".web-notice", text: "Nothing is bought yet. Turning this on now buys the next package for S$955."
        assert_select ".web-renewal", text: /Turning this on buys the next package now: S\$955 from your card\./
        assert_select "form[action='#{turn_on}'] button", text: "Turn on and pay S$955"

        shown = css_select("form[action='#{turn_on}'] input[name=shown_cents]").sole["value"]
        assert_enqueued_with(job: RenewPackageJob, args: [ purchase.id ]) { post turn_on, params: { shown_cents: shown } }
        assert purchase.reload.auto_renew
        assert_equal "Your 10 hours of tennis renews automatically. The next package is being bought now for S$955.", flash[:notice]
        assert_no_enqueued_jobs(only: RenewPackageJob) { post turn_on, params: { shown_cents: shown } }
      end
    end
  end

  test "more lessons were booked since Home was read, so turning it on takes two packages: nothing is bought until the button says so" do
    with_payments do
      at_sample_time do
        sign_in
        give_card(lisa)
        post "#{path}/buy", params: { auto_renew: "1" }
        purchase = purchases.sole
        purchase.update!(auto_renew: false)
        turn_on = "/account/packages/#{purchase.id}/auto_renew_on"
        ten_hours = ->(day) { create_confirmed(learner: :chloe, payer: lisa, starts_at: t("#{day} 08:00"), ends_at: t("#{day} 18:00")) }
        fields = -> { css_select("form[action='#{turn_on}'] input[type=hidden][name]").to_h { [ _1["name"], _1["value"] ] } }
        ten_hours.("2026-12-14")
        get "/home"
        read = fields.call
        ten_hours.("2026-12-15")

        assert_no_enqueued_jobs(only: RenewPackageJob) { post turn_on, params: read }
        assert_not purchase.reload.auto_renew
        follow_redirect!
        assert_select ".web-notice", text: /\ANothing is bought yet\./
        assert_not_equal read, fields.call
        assert_enqueued_with(job: RenewPackageJob, args: [ purchase.id ]) { post turn_on, params: fields.call }
      end
    end
  end

  test "only the student who bought a package can turn its renewal off" do
    give_card(lisa)
    with_payments do
      at_sample_time do
        sign_in
        post "#{path}/buy"
        purchase = purchases.sole
        delete "/auth"
        sign_in(sarah)
        post "/account/packages/#{purchase.id}/auto_renew_off"
        assert_response :not_found
        assert purchase.reload.auto_renew
      end
    end
  end

  test "a Paid upfront package puts the price less the fee in the coach's wallet when it is bought" do
    @package.update!(payout: "upfront")
    give_card(lisa)
    with_payments do
      at_sample_time do
        sign_in
        post "#{path}/buy"
      end

      purchase = purchases.sole
      earning = CoachEarning.where(package_purchase: purchase).sole
      assert_equal [ "package_upfront", 91_512, nil, t("2026-12-12 08:45") ],
                   [ earning.source, earning.amount_cents, earning.lesson_id, earning.earned_at ]
      assert_equal [ "upfront", 91_512 ], [ purchase.payout, purchase.paid_out_cents ]
      assert purchase.settled?
    end
  end

  test "a declined card buys nothing" do
    give_card(lisa)
    with_payments do |fake|
      fake.decline_with = "card_declined"
      at_sample_time do
        sign_in
        post "#{path}/buy"
        assert_redirected_to path
        assert_equal Copy.refusal("package_card_declined"), flash[:buy_error]
        get path
        assert_includes response.body, "Your card was declined, so nothing was bought."
        assert_includes response.body, "Pay S$955"
      end

      purchase = purchases.sole
      assert_equal [ "failed", "card_declined" ], [ purchase.status, purchase.failure_code ]
      assert_equal [ purchase.intent_id ], fake.released
      assert_empty fake.captured
      assert_empty credit
    end
  end

  test "when the bank wants to approve it, Lisa approves in Airwallex's form and gets the credit" do
    give_card(lisa)
    with_payments do |fake|
      fake.needs_action = true
      at_sample_time do
        sign_in
        post "#{path}/buy"
        assert_redirected_to path
        get path
        assert_includes response.body, "Your bank wants you to approve this payment. S$955 is taken from your card once you have."
        assert_includes response.body, "Approve with your bank"
        assert_includes response.body, %(data-busy="Opening the payment form")
        assert_select "noscript", text: "To approve this payment, turn on JavaScript in your browser."
        assert_select "#pay-start[hidden]", 1
        # What the page says, out loud too, from the bank's yes until HiCoach has checked it.
        assert_select "#pay-lead[role=status]" do |lead|
          assert_equal "Your bank has approved it. Finishing your payment.", lead.first["data-finishing"]
        end
        assert_select "script", text: /The form is finished, but HiCoach couldn\\'t be reached to check it/
        assert_empty credit

        post "#{path}/pay", params: { intent_id: "int_someone_elses" }, as: :json
        assert_response :unprocessable_entity
        assert_equal Copy.refusal("payment_not_approved"), response.parsed_body["error"]

        post "#{path}/setup", as: :json
        assert_response :ok
        setup = response.parsed_body
        assert_equal %w[amount_cents client_secret currency customer_id env intent_id], setup.keys.sort
        # The form finishing without the bank's approval gives nothing.
        post "#{path}/pay", params: { intent_id: setup["intent_id"] }, as: :json
        assert_response :unprocessable_entity
        assert_empty credit

        fake.approve(setup["intent_id"])
        post "#{path}/pay", params: { intent_id: setup["intent_id"] }, as: :json
        assert_response :ok
        assert_equal({ "done" => true }, response.parsed_body)
        # "Check again", when that answer never reached the page: bought once, taken once.
        post "#{path}/pay", params: { intent_id: setup["intent_id"] }, as: :json
        assert_response :ok
        assert_equal [ [ setup["intent_id"], 95_500 ] ], fake.captured
        get path
        assert_includes response.body, "Your package is bought"
      end

      assert_equal %w[failed paid], purchases.pluck(:status).sort
      assert_equal 600, credit.sole.minutes
    end
  end

  test "a coach switched off while the bank's form is open: nothing is taken, and the page opens again without it" do
    give_card(lisa)
    with_payments do |fake|
      at_sample_time do
        sign_in
        post "#{path}/setup", as: :json
        intent_id = response.parsed_body.fetch("intent_id")
        coach.user.update_columns(switched_off_at: Time.current)
        fake.approve(intent_id)
        post "#{path}/pay", params: { intent_id: intent_id }, as: :json
        assert_response :unprocessable_entity
        assert_equal true, response.parsed_body["reload"]
        get path
        assert_select "p.web-error", Copy.refusal("package_link_closed")
        assert_select "#pay-start", 0
        assert_equal [ [], [ intent_id ] ], [ fake.captured, fake.released ]
      end
    end
  end

  test "a card from outside Singapore typed into the form is let go and buys nothing" do
    give_card(lisa)
    with_payments do |fake|
      at_sample_time do
        sign_in
        post "#{path}/setup", as: :json
        intent_id = response.parsed_body.fetch("intent_id")
        fake.approve(intent_id, issuer_country: "US")
        post "#{path}/pay", params: { intent_id: intent_id }, as: :json
        assert_response :unprocessable_entity
        assert_equal Copy.refusal("card_not_singapore"), response.parsed_body["error"]
        assert_equal [ intent_id ], fake.released
      end
      assert_empty fake.captured
      assert_empty credit
      assert_equal [ "failed", "card_not_singapore" ], purchases.sole.attributes.values_at("status", "failure_code")
    end
  end

  test "the form's addresses need a sign-in, and aren't there for a wrong code" do
    with_payments do
      at_sample_time do
        post "#{path}/setup", as: :json
        assert_response :forbidden
        post "#{path}/pay", params: { intent_id: "int_1" }, as: :json
        assert_response :forbidden
        post "/p/AAAAA-BBBBB/setup", as: :json
        assert_response :not_found
        post "#{path}/buy"
        assert_redirected_to path
      end
      assert_empty purchases
    end
  end

  test "a link sent to Lisa is for her account alone" do
    at_sample_time do
      sign_in(sarah)
      get path
      assert_includes response.body, "This link is for another account"
      assert_includes response.body, "Sign out"
      assert_not_includes response.body, "Get this package"
      # Nothing of the package (spec, "Buying a package link in the app", 16 Dec 2026); signed out, who it's for may read it.
      assert_no_match(/S\$|hours of|Use it by/, css_select("main").text)

      post "#{path}/buy"
      assert_equal Copy.refusal("link_other_account"), flash[:buy_error]
    end
    assert_empty purchases
    assert_empty credit(sarah)
  end

  test "a link for a new student is bought by whoever signs in first, and then says so to anyone else" do
    @link.update!(payer: nil, learner: nil)
    sarah.update!(roles: [])
    at_sample_time do
      sign_in(sarah)
      get path
      assert_includes response.body, "Get this package"
      post "#{path}/buy"
      get path
      assert_includes response.body, "Your package is bought"
    end
    assert_equal 600, credit(sarah).sole.minutes
    assert_equal [ "student" ], sarah.reload.roles
    assert_equal sarah, @link.reload.claimed_by

    delete "/auth"
    at_sample_time do
      sign_in
      get path
      assert_includes response.body, "This package has been bought"
      assert_not_includes response.body, "Sarah"
      assert_select ".web-detail form[action='/auth'] button", "Sign out", "the way to the account that bought it"
      post "#{path}/buy"
      assert_equal Copy.refusal("package_link_closed"), flash[:buy_error]
    end
    assert_empty credit
  end

  # The app sends Lisa to ?approve=1 when her bank wants to approve the payment (the API's web_url).
  test "?approve=1 opens the bank's form only for the account the link is for, and nothing is paid without it" do
    with_payments do |fake|
      at_sample_time do
        form = "#{path}?approve=1&auto_renew=1"
        get form
        assert_select "#pay-start", count: 0
        post "#{path}/setup", as: :json
        assert_response :forbidden

        [ users(:marcus), coach.user ].each do |user|
          sign_in(user)
          get form
          assert_select "#pay-start", count: 0
          post "#{path}/setup", as: :json
          assert_response :unprocessable_entity
          delete "/auth"
        end

        # Lisa while she owes for a lesson: what she owes comes first, as without the address.
        sign_in
        owed = UnpaidCharge.stub(:owing_by?, true) do
          get form
          assert_select "#pay-start", count: 0
          post "#{path}/setup", as: :json
          response.status
        end
        assert_equal 422, owed

        get form
        assert_select "#pay-start[data-auto-renew='1']", text: "Approve with your bank"
      end
      assert_empty purchases
      assert_empty fake.held
    end
  end

  test "the coach sees what their student sees, and can't buy their own package" do
    @link.update!(payer: nil, learner: nil)
    at_sample_time do
      sign_in(coach.user)
      get path
      assert_includes response.body, "Your package link"
      assert_includes response.body, "This is what your student sees."
      assert_includes response.body, "S$955 · S$95.50 an hour"
      assert_not_includes response.body, "Get this package"

      post "#{path}/buy"
      assert_equal Copy.refusal("link_other_account"), flash[:buy_error]
    end
    assert_empty purchases
  end

  test "the link shows the package's price as it is now, and closes while the package is paused or once the link is cancelled" do
    at_sample_time do
      sign_in
      @package.update!(price_cents: 90_000)
      get path
      assert_includes response.body, "S$900 · S$90 an hour"

      @package.update!(status: "paused")
      get path
      assert_includes response.body, "This link has closed"
      assert_includes response.body, "Ask Daniel for a new link"
      assert_not_includes response.body, "S$900"
      post "#{path}/buy"
      assert_equal Copy.refusal("package_link_closed"), flash[:buy_error]

      @package.update!(status: "active")
      get path
      assert_includes response.body, "Get this package"

      @link.update!(cancelled_at: Time.current)
      get path
      assert_includes response.body, "This link has closed"

      @link.update!(cancelled_at: nil)
      @package.update!(status: "deleted")
      get path
      assert_includes response.body, "This link has closed"
    end
    assert_empty purchases
  end

  test "someone with a lesson that isn't paid for pays for it before buying" do
    give_card(lisa)
    old = create_confirmed(learner: :chloe, payer: lisa, status: "completed",
                           starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    UnpaidCharge.create!(lesson: old, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
    with_payments do |fake|
      at_sample_time do
        sign_in
        get path
        assert_includes response.body, "You still have something to pay. Pay it before you buy a package."
        assert_includes response.body, "/account/card?return_to=#{path}"
        assert_not_includes response.body, "Pay S$955"

        post "#{path}/buy"
        assert_equal Copy.refusal("package_owed"), flash[:buy_error]
      end
      assert_empty fake.captured
      assert_empty purchases
    end
  end

  test "the same package with an hour left still renews: the page says so above every button that pays" do
    give_card(lisa)
    with_paynow do
      at_sample_time do
        first = Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: @package, payer: lisa), lisa, now: Time.current).call
        first.credit_batch.update!(minutes: 60)
        sign_in
        get path
        line = "You already have this package, and it renews automatically. It is down to its last hour: once that is booked, S$955 is taken from your card. " \
               "Your weekly lesson can book it by itself, as soon as Sun 13 Dec."
        assert_select "#buy p.web-money", text: line, count: 1
        assert_operator response.body.index("You already have this package"), :<, response.body.index('id="paynow-start"')
        assert_operator response.body.index("You already have this package"), :<, response.body.index('id="buy-pay"')
      end
    end
  end

  test "her booked lessons use all of the package: Renew automatically starts off, and stays as she sets it" do
    give_card(lisa)
    @package.update!(hours: 2, price_cents: 15_000)
    Lesson.where(payer: lisa).update_all(status: "cancelled")
    CreditBatch.where(payer: lisa).update_all(expires_on: Date.new(2026, 12, 1))
    ticked = -> { css_select("#buy input[type=checkbox][name=auto_renew]").sole.key?("checked") }
    with_payments do |fake|
      at_sample_time do
        sign_in
        get path
        assert ticked.call, "nothing uses all of it"

        2.times { |week| chloes_lesson(t("2026-12-16 16:00") + week.weeks) }
        get path
        assert_not ticked.call
        assert_select "#buy p.web-money", text: /\AWith "Renew automatically" on, it renews at once: another S\$150 is taken from your card/
        # On, and a code is tried or the card changed: still on.
        post "#{path}/promo", params: { promo_typed: "", auto_renew: "1" }
        follow_redirect!
        assert ticked.call

        get path
        perform_enqueued_jobs(only: RenewPackageJob) { post "#{path}/buy", params: { auto_renew: "0", shown_cents: 15_000 } }
        assert_equal [ 15_000 ], fake.captured.map(&:last)
      end
    end
  end

  test "a package that is renewing for her can't be bought by hand meanwhile, and the page says so in place of the button" do
    give_card(lisa)
    with_payments do |fake|
      at_sample_time do
        link = PackageLink.find_by_code(path.delete_prefix("/p/"))
        before = PackagePurchase.create!(package: link.package, coach_profile: link.coach_profile, sport: link.package.sport, payer: lisa, hours: 10,
                                         price_cents: 95_500, expiry_weeks: 4, payout: "per_lesson", status: "paid", renewed_at: Time.current)
        PackagePurchase.create!(before.slice(:package, :coach_profile, :sport, :payer, :hours, :price_cents, :expiry_weeks, :payout)
                                      .merge(renewed_from: before, status: "starting"))
        sign_in
        [ path, "#{path}?approve=1" ].each do |address|
          get address
          assert_select ".web-box p", text: Copy.refusal("package_renewing"), count: 1
          assert_select "#buy", false
        end
        post "#{path}/buy"
        follow_redirect!
        assert_select "p", text: Copy.refusal("package_renewing"), count: 1
      end
      assert_empty fake.captured
    end
  end

  test "a login HiCoach stopped from booking can't buy a package" do
    BookingStop.create!(user: lisa, stopped_by: lisa, reason: "Card disputes", stopped_at: t("2026-12-11 10:00"))
    at_sample_time do
      sign_in
      get path
      assert_includes response.body, "Your account can&#39;t book right now. Message HiCoach on WhatsApp at +65 9737 5966."
      assert_select %(a.web-button[href="https://wa.me/6597375966"]), text: "Message HiCoach"
      assert_not_includes response.body, "Get this package"

      post "#{path}/buy"
    end
    assert_equal Copy.refusal("account_stopped"), flash[:buy_error]
    assert_empty purchases
  end

  test "a coach whose account is switched off has no Message here: their chat is not found" do
    users(:daniel).update_columns(switched_off_at: Time.current)
    at_sample_time { get path }
    assert_response :ok
    assert_select "a[href^='/chat/']", count: 0
  end

  # The look of the app's link screen (piece 6a), which a package link shares with a lesson link.
  test "the band heads the page with the package and Daniel; signed out there is no way back" do
    at_sample_time { get path }
    assert_select ".web-head h1", text: "10 hours of tennis"
    assert_select ".web-head-about", text: "Daniel Reyes"
    assert_select ".web-head-back", count: 0
    assert_select ".web-facts", text: /S\$955 · S\$95.50 an hour/
    assert_select ".web-sign-in-box h2", text: "Sign in to buy"
    assert_select ".web-actions a.web-action[href=?]", "/chat/daniel-reyes", text: "Message Daniel"
  end

  test "signed in, the buy box has Renew automatically as a switch, the price and one Pay button; bought shows the chip" do
    give_card(lisa)
    with_payments do
      at_sample_time do
        sign_in
        get path
        assert_select ".web-head-back[href='/home']", text: "Home"
        assert_select "form.web-box label.web-toggle input[type=checkbox][name=auto_renew][aria-describedby='auto-renew-hint']"
        assert_select "form.web-box button[type=submit]", text: "Pay S$955", count: 1

        post "#{path}/buy"
        get path
      end
    end
    assert_select ".web-head .web-chip-booked", text: "Bought"
    assert_select "a.web-button", text: "Book a lesson with Daniel"
  end

  test "a declined card is said at the top of the page" do
    give_card(lisa)
    with_payments do |fake|
      fake.decline_with = "card_declined"
      at_sample_time do
        sign_in
        post "#{path}/buy"
        get path
      end
    end
    assert_select ".web-detail > p.web-error[role=alert]:first-child", text: /Your card was declined, so nothing was bought/
  end

  # A switched-off coach (spec, "switched off"): Buy refuses, so the page doesn't offer it, and nobody can ask them
  # for another link. A bought package keeps its page, without the way to a booking page that isn't there.
  test "a link of a coach whose account is switched off has closed, signed in or not, and says why" do
    coach.user.update_columns(switched_off_at: Time.current)
    at_sample_time do
      get path
      assert_select "h1", "This link has closed"
      assert_includes css_select("main").text, Copy.refusal("coach_off")
      assert_not_includes css_select("main").text, "Ask Daniel"
      assert_select "main a.web-button[href='/explore']", "Find a coach"

      sign_in
      get path
      assert_select "h1", "This link has closed"
      assert_select "form[action$='/buy']", 0
    end
  end

  test "a bought package of a coach who was switched off since still says what it holds, with no way to book" do
    at_sample_time do
      sign_in
      post "#{path}/buy"
      coach.user.update_columns(switched_off_at: Time.current)
      get path
      assert_select "h1", "Your package is bought"
      assert_select "main a[href='/daniel-reyes']", 0
      assert_select "main a[href='/home']", "Your lessons"
    end
  end
  test "Daniel, opening a package link of his that is bought or closed, isn't sent to sign in or to ask himself" do
    users(:daniel).update!(password: "correct-horse", whatsapp_number: "+6591234567")
    at_sample_time do
      Packages::Buy.new(@link, lisa, now: Time.current, auto_renew: false).call
      sign_in(users(:daniel))
      get path
      assert_includes css_select("main").text, "Your student bought it. Their credit is in your coach app."
      assert_select ".web-detail .web-button", count: 0

      get "/p/#{PackageLink.create!(coach_profile: coach, package: @link.package, cancelled_at: Time.current).display_code}"
      assert_select "h1", "This link has closed"
      assert_includes css_select("main").text, "Nobody can buy through it. You can send a new one from your coach app."
    end
  end
end
