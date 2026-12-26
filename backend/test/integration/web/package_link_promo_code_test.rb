require "test_helper"

# A coach's promo code on the package page, hicoach.app/p/CODE (spec, "Promo codes", "A coach's code on a
# package"; slice 11, piece 15). Sat 12 Dec 2026, 8:45 am. Daniel sends Lisa his 10 hours of tennis for S$955
# and has the code SUMMER, S$40 off, for lessons and packages.
class WebPackageLinkPromoCodeTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    @link = PackageLink.create!(coach_profile: coach, package: @package, payer: lisa)
    give_card(lisa)
  end

  def code(word = "SUMMER", coach_profile: coach, packages: true, **discount)
    PromoCode.create!({ code: word, coach_profile: coach_profile, packages: packages, weekly_weeks: 1, amount_off_cents: 4000 }
                        .merge(discount.key?(:percent_off) ? { amount_off_cents: nil } : {}).merge(discount))
  end

  def path = "/p/#{@link.display_code}"

  def sign_in
    lisa.update!(password: "correct-horse")
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: path }
  end

  # "Apply" beside the code, then the page it opens.
  def apply(typed, **more)
    post "#{path}/promo", params: { promo_typed: typed, auto_renew: "1" }.merge(more)
    follow_redirect!
  end

  # What a browser sends from the buy box: every field as the page drew it, the tick box only while ticked.
  def form_fields
    css_select("form#buy input[name]").reject { _1["type"] == "checkbox" && !_1["checked"] }.to_h { [ _1["name"], _1["value"].to_s ] }
  end

  def promo_box = css_select("#package-promo").sole["name"]

  # The buy button pressed in a browser, with typed in the code's box when it was changed after the page was drawn.
  def press_pay(typed: nil)
    post "#{path}/buy", params: form_fields.merge(typed ? { promo_box => typed } : {})
  end

  # The page opened, the code typed in its box and "Apply" pressed in a browser, then the page it opens.
  def apply_in_browser(typed, untick: false)
    get path
    fields = form_fields.merge(promo_box => typed).merge(untick ? { "auto_renew" => "0" } : {})
    post css_select("#buy button[formaction='#{path}/promo']").sole["formaction"], params: fields
    follow_redirect!
  end

  # Tests run with the forgery check off, and a browser doesn't.
  def with_forgery_check
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  def money_line = css_select("#buy p.web-money").last.text
  def credit = CreditBatch.where(payer: lisa, coach_profile: coach)

  test "the Promo code row shows only while this coach has a code running that works on packages" do
    with_payments do
      sign_in
      get path
      assert_select "#package-promo", count: 0

      code("LESSONS", packages: false)
      PromoCode.create!(code: "HICOACH", percent_off: 10)
      code("ENDED", ends_on: Date.new(2026, 12, 11))
      code("STOPPED").update!(stopped_at: Time.current)
      code("MEIS", coach_profile: coach_profiles(:mei))
      get path
      assert_select "#package-promo", count: 0

      code
      get path
      assert_select "details.web-pick:not([open]) summary", text: /Promo code\s+Add/
      assert_select "#package-promo[name=promo_typed][maxlength='40'][value='']"
      assert_equal "", css_select("form#buy input[type=hidden][name=promo_code]").sole["value"].to_s
      assert_select "button[formaction='#{path}/promo']", text: "Apply"
      assert_select "#package-promo-hint", text: "Type a code Daniel gave you. What it takes off shows before you pay."
      assert_equal "S$955 is taken from your card now for 10 hours of tennis with Daniel.", money_line
      assert_select "#buy button[type=submit]:not([formaction])", text: "Pay S$955"

      # Signed out there is nothing to type a code into: signing in comes first.
      delete "/auth"
      get path
      assert_select "#package-promo", count: 0
    end
  end

  # "Change" beside the card: the page comes back as she left it, with no yes to future charges she had said no to.
  test "changing the card keeps the code and the unticked box" do
    code
    with_payments do
      sign_in
      get "#{path}?auto_renew=0&promo_code=SUMMER"
      assert_select "#buy button[formaction='#{path}/card']", text: "Change"
      post "#{path}/card", params: form_fields
      assert_redirected_to "/account/card?#{{ return_to: "#{path}?auto_renew=0&promo_code=SUMMER" }.to_query}"
      follow_redirect!
      back = css_select(".web-head-back").sole["href"]
      assert_equal [ back, "Back to the package" ], [ css_select("#card-start").sole["data-return"], css_select(".web-head-back").text.strip ]

      get back
      assert_select "#buy-pay[data-busy='Paying S$915']", text: "Pay S$915"
      assert_select "#buy input[type=checkbox][name=auto_renew]:not([checked])"
    end
    assert_not @link.reload.bought?
  end

  test "Apply shows what the code takes off before paying, keeps the box as it was, and Pay takes the discounted price" do
    code
    with_payments do |fake|
      sign_in
      post "#{path}/promo", params: { promo_typed: " summer ", auto_renew: "0" }
      assert_redirected_to "#{path}?auto_renew=0&promo_code=summer#buy"
      follow_redirect!

      assert_select "details.web-pick[open] .web-pick-value.web-pick-set", text: "SUMMER"
      assert_select "#package-promo[value=SUMMER]"
      assert_select "#package-promo-error", count: 0
      assert_equal "This package is S$915 (S$40 off with SUMMER). S$915 is taken from your card now for 10 hours of tennis with Daniel.", money_line
      # The new price takes the focus, so a screen reader says it.
      assert_select "#buy p.web-money[data-answer]", text: money_line
      assert css_select("body > script").any? { _1.text.include?("shown.focus()") }
      assert_select "#buy button[type=submit]:not([formaction])", text: "Pay S$915"
      assert_select "#buy input[type=checkbox][name=auto_renew]:not([checked])"
      # Open money point 3: a renewal is at the package's own price, said before paying.
      assert_select "#auto-renew-hint", text: /SUMMER comes off this purchase only, so a renewal costs the full price, S\$955 today\./
      assert_empty PackagePurchase.all
      assert_equal 0, PromoCodeUse.count

      post "#{path}/buy", params: { promo_code: "SUMMER", auto_renew: "0" }
      assert_redirected_to path
      purchase = PackagePurchase.where(package_link: @link).sole
      assert_equal [ [ purchase.intent_id, 91_500 ] ], fake.captured
      assert_equal [ 91_500, 4000, false ], [ purchase.charged_cents, purchase.promo_off_cents, purchase.auto_renew ]

      follow_redirect!
      assert_includes response.body, "Your package is bought"
      assert_includes response.body, "S$915 (S$40 off with SUMMER)"
      assert_not_includes response.body, "S$955"
    end
  end

  test "a code that can't be used says why before paying, stays in its box to be put right, and the price stays as it was" do
    code("LESSONS", packages: false)
    code("NINETY", percent_off: 90)
    code
    @package.update!(price_cents: 5000)
    with_payments do
      sign_in
      { "lessons" => "LESSONS is for lessons, not packages.",
        "NINETY" => "NINETY would bring this package under S$5.71, the lowest price a 10-hour package can have, so it can't be used here.",
        "nope" => "NOPE isn't a code we know. Check the spelling." }.each do |typed, sentence|
        apply(typed)
        assert_select "details.web-pick[open] #package-promo-error[role=alert]", text: sentence
        assert_select "#package-promo[aria-invalid=true][aria-describedby='package-promo-error package-promo-hint'][value='#{typed}']"
        assert_includes response.body, "shown.focus()"
        assert_select "#buy input[type=hidden][name=promo_code]:not([value])"
        assert_equal "S$50 is taken from your card now for 10 hours of tennis with Daniel.", money_line
        assert_select "#buy button[type=submit]:not([formaction])", text: "Pay S$50"
      end
    end
  end

  test "Pay with a code that can't be used buys nothing and says why at the top of the page" do
    code("LESSONS", packages: false)
    with_payments do |fake|
      sign_in
      post "#{path}/buy", params: { promo_code: "LESSONS" }
      assert_redirected_to path
      follow_redirect!
      assert_select "p.web-error[role=alert]", text: "LESSONS is for lessons, not packages."
      assert_select "#buy button[type=submit]:not([formaction])", text: "Pay S$955"
      assert_empty fake.captured
      assert_empty PackagePurchase.all
      assert_empty credit
    end
  end

  # Open money point 2.
  test "a 100% code: the page says nothing is taken, and the package is given with no payment" do
    free = code("FREE100", percent_off: 100)
    with_payments do |fake|
      sign_in
      apply("free100")
      assert_equal "This package is S$0 (S$955 off with FREE100). Nothing is taken from your card.", money_line
      assert_select "#buy button[type=submit]:not([formaction])", text: "Get this package"
      assert_select ".web-pay-card", count: 0

      fake.down = true
      post "#{path}/buy", params: { promo_code: "FREE100" }
      assert_redirected_to path
      follow_redirect!
      assert_includes response.body, "Your package is bought"
      assert_includes response.body, "S$0 (S$955 off with FREE100)"
      assert_includes response.body, "You now have 10 h of tennis credit"
      purchase = PackagePurchase.where(package_link: @link).sole
      assert_equal [ "paid", 0, nil, 1 ], [ purchase.status, purchase.charged_cents, purchase.intent_id, free.uses.counted.count ]
      assert_empty CoachEarning.where(package_purchase: purchase)
    end
  end

  test "a declined card keeps the code on the page for the next try" do
    promo = code
    with_payments do |fake|
      fake.decline_with = "card_declined"
      sign_in
      post "#{path}/buy", params: { promo_code: "SUMMER" }
      assert_redirected_to "#{path}?promo_code=SUMMER"
      follow_redirect!
      assert_select "p.web-error", text: Copy.refusal("package_card_declined")
      change = css_select(".web-error + a.web-button").sole
      assert_equal [ "Change your card", "/account/card?#{{ return_to: "#{path}?promo_code=SUMMER" }.to_query}" ], [ change.text, change["href"] ]
      assert_select "#buy button[type=submit]:not([formaction])", text: "Pay S$915"
      assert_equal 0, promo.uses.counted.count
    end
  end

  test "when the bank wants to approve it, the form is opened for the discounted price with the code kept" do
    promo = code
    with_payments do |fake|
      fake.needs_action = true
      sign_in
      post "#{path}/buy", params: { promo_code: "summer" }
      assert_redirected_to path
      # The use stays hers while the bank is waited for, so the code stopping meanwhile doesn't change the
      # price she pressed.
      assert_equal 1, promo.uses.counted.count
      promo.update!(stopped_at: Time.current)
      follow_redirect!
      assert_includes response.body, "Your bank wants you to approve this payment. S$915 (S$40 off with SUMMER) is taken from your card once you have."
      assert_select "#pay-start[data-promo-code=SUMMER]"
      assert_select "#pay-not-now[href*='promo_code=SUMMER']"
      assert_select "section[aria-label='Approve with your bank'] p.web-error:not([hidden])", count: 0

      post "#{path}/setup", params: { promo_code: "SUMMER", auto_renew: "1" }, as: :json
      assert_response :ok
      assert_equal 91_500, fake.intent(response.parsed_body.fetch("intent_id")).amount_cents

      # She loads the page again while the bank's form is open: the same price, and the form opens for it again.
      get "#{path}?approve=1&promo_code=SUMMER"
      assert_includes response.body, "S$915 (S$40 off with SUMMER) is taken from your card once you have."
      assert_select "section[aria-label='Approve with your bank'] p.web-error:not([hidden])", count: 0
      post "#{path}/setup", params: { promo_code: "SUMMER", auto_renew: "1" }, as: :json
      assert_response :ok
      intent_id = response.parsed_body.fetch("intent_id")
      assert_equal [ 91_500, 1 ], [ fake.intent(intent_id).amount_cents, promo.uses.counted.count ]
      fake.approve(intent_id)
      post "#{path}/pay", params: { intent_id: intent_id }, as: :json
      assert_response :ok
      assert_equal [ [ intent_id, 91_500 ] ], fake.captured
      assert_equal [ 600, 1 ], [ credit.sole.minutes, promo.uses.counted.count ]
    end
  end

  test "the approval page says why when the code it was opened with can't be used, and the price it then asks for" do
    code("LESSONS", packages: false)
    with_payments do
      sign_in
      get "#{path}?approve=1&promo_code=LESSONS"
      assert_select "section[aria-label='Approve with your bank'] p.web-error[role=alert]", text: "LESSONS is for lessons, not packages."
      assert_includes response.body, "S$955 is taken from your card once you have."
      assert_select "#pay-start[data-promo-code='']"
    end
  end

  test "the bank's form asked for with a code that takes the whole price gives the package and says it is done" do
    code("FREE100", percent_off: 100)
    with_payments do |fake|
      sign_in
      post "#{path}/setup", params: { promo_code: "FREE100" }, as: :json
      assert_response :ok
      assert_equal({ "done" => true }, response.parsed_body)
      assert_equal 600, credit.sole.minutes
      assert_empty fake.held
    end
  end

  # "Apply" and the buy button send the same form, with its one token, to two addresses.
  test "the buy box's own token is taken by Apply and by the buy button, and neither works without it" do
    promo = code
    with_payments do |fake|
      sign_in
      with_forgery_check do
        get path
        token = css_select("form#buy input[name='authenticity_token']").sole["value"]

        post "#{path}/promo", params: { promo_typed: "SUMMER", auto_renew: "1" }
        assert_response :unprocessable_content
        post "#{path}/buy", params: { promo_code: "SUMMER", auto_renew: "1" }
        assert_response :unprocessable_content
        assert_empty credit

        post "#{path}/promo", params: { promo_typed: "SUMMER", auto_renew: "1", authenticity_token: token }
        assert_redirected_to "#{path}?auto_renew=1&promo_code=SUMMER#buy"
        post "#{path}/buy", params: { promo_code: "SUMMER", auto_renew: "1", authenticity_token: token }
        assert_redirected_to path
        assert_equal [ 91_500 ], fake.captured.map(&:last)
        assert_equal [ 600, 1 ], [ credit.sole.minutes, promo.uses.counted.count ]
      end
    end
  end

  # The box and the button are one form. The button pays for the code that was applied, which is what it
  # says; what sits in the box when it is pressed changes nothing until "Apply" has shown its price.
  test "the button takes the price it shows when the code's box was emptied after Apply" do
    promo = code
    with_payments do |fake|
      sign_in
      with_forgery_check do
        apply_in_browser("SUMMER")
        assert_select "#buy button[type=submit]:not([formaction])", text: "Pay S$915"
        press_pay(typed: "")
        assert_redirected_to path
        assert_equal [ 91_500 ], fake.captured.map(&:last)
        assert_equal [ 4000, 1 ], [ PackagePurchase.where(package_link: @link).sole.promo_off_cents, promo.uses.counted.count ]
      end
    end
  end

  test "the button takes the price it shows when another code was typed after Apply and never applied" do
    promo = code
    small = code("TENOFF", amount_off_cents: 1000)
    with_payments do |fake|
      sign_in
      with_forgery_check do
        apply_in_browser("SUMMER")
        assert_select "#buy button[type=submit]:not([formaction])", text: "Pay S$915"
        press_pay(typed: "TENOFF")
        assert_redirected_to path
        assert_equal [ 91_500 ], fake.captured.map(&:last)
        assert_equal [ 1, 0 ], [ promo.uses.counted.count, small.uses.count ]
      end
    end
  end

  test "the page keeps no more of what was typed than the box takes, the same 40 characters as the booking page's box" do
    code
    sign_in
    post "#{path}/promo", params: { promo_typed: "A" * 60, auto_renew: "1" }
    assert_redirected_to "#{path}?auto_renew=1&promo_code=#{'A' * 40}#buy"
    assert_equal [ 40, 40 ], [ PackageLinks::Page.new(@link, lisa, now: Time.current).promo_max,
                               Student::BookingPage.new(coach, lisa, now: Time.current).promo_max ]
  end

  test "a code typed and never applied is not used: the button takes the price it shows" do
    promo = code
    with_payments do |fake|
      sign_in
      with_forgery_check do
        get path
        assert_select "#buy button[type=submit]:not([formaction])", text: "Pay S$955"
        press_pay(typed: "SUMMER")
        assert_redirected_to path
        assert_equal [ 95_500 ], fake.captured.map(&:last)
        assert_equal [ nil, 0 ], [ PackagePurchase.where(package_link: @link).sole.promo_code, promo.uses.count ]
      end
    end
  end

  test "a code that stopped working between Apply and the button buys nothing, is taken out, and leaves Renew automatically unticked" do
    promo = code
    with_payments do |fake|
      sign_in
      with_forgery_check do
        apply_in_browser("SUMMER", untick: true)
        assert_select "#buy input[type=checkbox][name=auto_renew]:not([checked])"
        promo.update!(stopped_at: Time.current)

        press_pay
        assert_redirected_to "#{path}?auto_renew=0"
        follow_redirect!
        assert_select "p.web-error[role=alert]", text: "SUMMER has ended."
        assert_select "#buy input[type=checkbox][name=auto_renew]:not([checked])"
        assert_select "#buy button[type=submit]:not([formaction])", text: "Pay S$955"
        assert_empty fake.captured
        assert_empty credit
      end
    end
  end

  test "a code typed in the address by someone who can't buy here is not read" do
    code
    get "#{path}?promo_code=SUMMER"
    assert_response :ok
    assert_not_includes response.body, "S$915"

    post "/auth/password", params: { email: coach.user.email, password: "correct-horse" }
    get "#{path}?promo_code=SUMMER"
    assert_includes response.body, "Your package link"
    assert_not_includes response.body, "S$915"
    assert_select "#package-promo", count: 0
  end
end
