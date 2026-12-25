require "test_helper"

# Buying a package from a coach's booking page (spec, "Buying a package from the coach's booking page"; Joshua,
# 21 Dec 2026: "its own button beside Book", "make it easy for people who want to buy a package"). Sat 12 Dec
# 2026, 8:45 am: Daniel teaches tennis at S$80 an hour and offers 10 hours for S$955; Lisa found his page.
class WebBookingPagePackagesTest < ActionDispatch::IntegrationTest
  PAGE = "/daniel-reyes".freeze
  LIST = "/daniel-reyes/packages".freeze

  setup do
    CoachSport.create!(coach_profile: coach, sport: tennis, hourly_rate_cents: 8000)
    @package = Package.create!(coach_profile: coach, sport: tennis, hours: 10, price_cents: 95_500)
  end

  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def coach = coach_profiles(:daniel)
  def tennis = sports(:tennis)
  def lisa = users(:lisa)
  def links = PackageLink.where(coach_profile: coach)
  def credit = CreditBatch.where(payer: lisa, coach_profile: coach)
  def button = css_select("a.web-book-packages")

  def sign_in(user = lisa, return_to: PAGE)
    user.update!(password: "correct-horse") if user.encrypted_password.blank?
    post "/auth/password", params: { email: user.email, password: "correct-horse", return_to: return_to }
    assert_redirected_to return_to
  end

  def stop(user) = BookingStop.create!(user: user, stopped_by: user, reason: "Card disputes", stopped_at: t("2026-12-11 10:00"))

  # Picks the package on the list and answers its link.
  def pick(package = @package)
    post "#{LIST}/#{package.id}"
    assert_response :redirect
    PackageLink.find_by_code(response.location[%r{/p/([^/]+)\z}, 1]) || flunk("not a package link page: #{response.location}")
  end

  test "the booking page has Buy a package beside Message, signed out and signed in; booking stays as it was" do
    at_sample_time { get PAGE }
    assert_equal [ "Buy a package", LIST ], [ button.sole.text.strip, button.sole["href"] ]
    assert_includes button.sole["class"], "web-button-secondary"
    assert_equal "Sign in to book", css_select(".web-book-welcome > a.web-button").sole.text.strip
    assert_equal [ "Message Daniel", "Buy a package" ], css_select(".web-book-ways a").map { _1.text.strip }

    at_sample_time do
      sign_in
      get PAGE
    end
    assert_equal LIST, css_select("header.web-head a.web-book-packages").sole["href"]
    assert_equal "Book now", css_select("form.web-book-form button[type=submit]").sole.text.strip
  end

  test "two packages with the same hours are told apart by price, and only a lone package has the main button" do
    at_sample_time do
      sign_in(return_to: LIST)
      get LIST
      buttons = -> { css_select("form[action^='#{LIST}/'] button") }
      assert_not_includes buttons.call.sole["class"], "web-button-secondary"

      Package.create!(coach_profile: coach, sport: tennis, hours: 10, price_cents: 75_000)
      get LIST
      assert_equal [ "See package: 10 hours of tennis, S$750", "See package: 10 hours of tennis, S$955" ], buttons.call.map { _1.text.strip }
      assert(buttons.call.all? { _1["class"].include?("web-button-secondary") })
    end
  end

  test "the button shows only while the coach has a package on offer that the visitor could buy" do
    @package.update!(status: "paused")
    at_sample_time { get PAGE }
    assert_empty button, "a paused package"

    @package.update!(status: "deleted")
    at_sample_time { get PAGE }
    assert_empty button, "a deleted package"

    # A sport the page takes no bookings for: Daniel hasn't set a rate for it.
    golf = Sport.create!(name: "Golf")
    CoachSport.create!(coach_profile: coach, sport: golf)
    Package.create!(coach_profile: coach, sport: golf, hours: 5, price_cents: 50_000)
    at_sample_time { get PAGE }
    assert_empty button, "a package of a sport with no rate"

    @package.update!(status: "active")
    at_sample_time { get PAGE }
    assert_equal 1, button.size

    coach.weekly_availabilities.destroy_all
    at_sample_time { get PAGE }
    assert_includes response.body, "Daniel isn&#39;t taking bookings here yet."
    assert_empty button, "a page that takes no bookings"
  end

  test "the coach, and a login HiCoach stopped from booking, get no button; one who owes or has no card does" do
    at_sample_time do
      sign_in users(:daniel)
      get PAGE
    end
    assert_includes response.body, "This is your booking page."
    assert_empty button

    delete "/auth"
    stop(lisa)
    at_sample_time do
      sign_in
      get PAGE
    end
    assert_select ".web-error[role=alert]", text: Copy.refusal("account_stopped")
    assert_select %(a.web-button[href="https://wa.me/6597375966"]), text: "Message HiCoach"
    assert_empty button
    BookingStop.where(user: lisa).update_all(lifted_at: Time.current)

    # With payments on Lisa has no card: the package's own page asks for one, as for a link Daniel sent.
    with_payments do
      at_sample_time { get PAGE }
      assert_includes response.body, "You add a card next."
      assert_equal 1, button.size
    end
  end

  test "the list shows each package on offer in the link page's words, by sport then hours, and is kept private" do
    @package.update!(expiry_weeks: 26)
    deal = Package.create!(coach_profile: coach, sport: tennis, hours: 5, price_cents: 34_000, discount_percent: 15)
    Package.create!(coach_profile: coach, sport: tennis, hours: 20, price_cents: 150_000, status: "paused")
    badminton = Sport.create!(name: "Badminton")
    CoachSport.create!(coach_profile: coach, sport: badminton, hourly_rate_cents: 6000)
    Package.create!(coach_profile: coach, sport: badminton, hours: 10, price_cents: 55_000)

    at_sample_time { get LIST }
    assert_response :ok
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
    head = css_select("header.web-head").sole
    assert_equal "Buy a package", head.css("h1").sole.text.strip
    assert_equal [ PAGE, "Book Daniel" ], [ head.css("a.web-head-back").sole["href"], head.css("a.web-head-back").sole.text.strip ]
    assert_includes head.text, "Daniel Reyes"
    assert_includes head.text, "Sign in to buy one, and you come back to this page."

    offers = css_select("section.web-offer")
    assert_equal [ "10 hours of badminton", "5 hours of tennis", "10 hours of tennis" ], offers.map { _1.css("h2").sole.text.strip }
    assert_not_includes response.body, "20 hours of tennis"
    # The plain price as the link page's row; credit bought today lasts the package's own weeks.
    assert_includes offers[2].text, "S$955 · S$95.50 an hour"
    assert_includes offers[2].css(".web-fact").last.text, "12 Jun 2027"
    assert_empty offers[2].css(".web-deal")
    # A package priced as a discount, as the link page shows the deal (Joshua, 20 Dec 2026).
    assert_equal "15% off", offers[1].css(".web-deal-badge").sole.text.strip
    assert_equal "Usually S$400", offers[1].css(".web-deal-was").sole.text.strip
    assert_equal "now S$340", offers[1].css(".web-deal-now").sole.text.strip
    assert_equal "You save S$60 on Daniel's S$80 hourly rate.", offers[1].css(".web-deal-line").sole.text.strip
    assert_equal [ "Use it by" ], offers[1].css(".web-fact dt").map { _1.text.strip }

    # Signed out, each package asks to sign in, which comes back here; nothing can be picked yet.
    assert_equal [ "#sign-in" ] * 3, offers.map { _1.css("a.web-button").sole["href"] }
    assert_includes offers[0].css("a.web-button").sole.text, "Sign in to buy"
    assert_equal LIST, css_select("#sign-in input[name=return_to]").first["value"]
    assert_empty css_select("section.web-offer form")
    assert_equal "/chat/daniel-reyes", css_select(".web-actions a.web-action").sole["href"]
  end

  test "signed in, picking a package opens its link page through a link of Lisa's own, and nothing is bought yet" do
    at_sample_time do
      sign_in return_to: LIST
      get LIST
      assert_includes css_select("header.web-head").sole.text, PackageLinks::Offered::OPEN_LINE
      form = css_select("section.web-offer form").sole
      assert_equal [ "#{LIST}/#{@package.id}", "post" ], [ form["action"], form["method"] ]
      assert_equal "See package: 10 hours of tennis", form.css("button.web-button").sole.text.strip

      link = pick
      assert_equal [ lisa, nil, @package, true, nil ],
                   [ link.payer, link.learner, link.package, link.from_booking_page, link.claimed_by ]
      assert_empty PackagePurchase.all
      assert_empty credit

      follow_redirect!
      assert_includes response.body, "10 hours of tennis"
      assert_includes response.body, "S$955 · S$95.50 an hour"
      assert_includes response.body, "It pays for your tennis lessons in person with Daniel, of any length, until it is used up."
      assert_includes response.body, "Get this package"
      # The way back is the list it was picked in, also when the page opens again; from Home it is Home.
      back = -> { css_select("a.web-head-back").sole.then { [ _1["href"], _1.text.strip ] } }
      assert_equal [ LIST, "Packages" ], back.call
      get "/p/#{link.display_code}", params: { auto_renew: "0" }
      assert_equal [ LIST, "Packages" ], back.call
      get "/home"
      get "/p/#{link.display_code}"
      assert_equal [ "/home", "Home" ], back.call

      # Picked again (the back button, a second click): the same link, not another.
      assert_equal link, pick
      assert_equal 1, links.count
    end
  end

  test "the package is bought on its link page as one Daniel sent: the saved card pays and the credit is Lisa's" do
    give_card(lisa)
    with_payments do |fake|
      at_sample_time do
        sign_in
        link = pick
        get "/p/#{link.display_code}"
        assert_includes response.body, "Paying with Visa ending 4242"
        assert_includes response.body, "Pay S$955"
        post "/p/#{link.display_code}/buy"
        get "/p/#{link.display_code}"
        assert_includes response.body, "Your package is bought"
        assert_includes response.body, "Daniel has been told. You now have 10 h of tennis credit. It expires on 11 Dec 2027."

        purchase = PackagePurchase.sole
        assert_equal [ link, lisa, "paid", 95_500, 10, 95_500, 52, "per_lesson", true ],
                     [ purchase.package_link, purchase.payer, purchase.status, purchase.charged_cents, purchase.hours,
                       purchase.price_cents, purchase.expiry_weeks, purchase.payout, purchase.auto_renew ]
        assert_equal [ [ purchase.intent_id, 95_500 ] ], fake.captured
        batch = credit.sole
        assert_equal [ 600, Date.new(2027, 12, 11), "package", purchase ], [ batch.minutes, batch.expires_on, batch.source, batch.package_purchase ]
        assert_equal lisa, link.reload.claimed_by
        told = Notification.where(user: coach.user, kind: "package_bought").sole
        assert_equal [ "Lisa Moh", 10, "Tennis", 95_500 ], told.data.values_at("payer_name", "hours", "sport_name", "price_cents")

        # To buy it again she picks it again: a link is bought once.
        again = pick
        assert_not_equal link, again
        assert_empty PackagePurchase.where(package_link: again)
      end
    end
  end

  test "a link Daniel already sent Lisa for the package is the one she buys through" do
    sent = PackageLink.create!(coach_profile: coach, package: @package, payer: lisa, learner: learners(:chloe))
    cancelled = PackageLink.create!(coach_profile: coach, package: @package, payer: lisa, cancelled_at: Time.current)
    at_sample_time do
      sign_in
      assert_equal sent, pick
    end
    assert_equal [ sent, cancelled ].map(&:id).sort, links.pluck(:id).sort
  end

  test "while HiCoach is closed no package is picked, and the list says why" do
    at_sample_time do
      sign_in
      Pause.create!(reason: "A fault", started_at: Time.current)
      post "#{LIST}/#{@package.id}"
      assert_redirected_to LIST
      follow_redirect!
      assert_empty css_select("[role=alert]")
      assert_equal "HiCoach is closed for a short while. You can buy a package once it is open again.", css_select("main [role=status]").sole.text.strip
    end
    assert_empty links
  end

  test "what can't be picked is refused in words and makes no link" do
    other = Package.create!(coach_profile: coach_profiles(:mei), sport: tennis, hours: 10, price_cents: 90_000)

    post "#{LIST}/#{@package.id}"
    assert_redirected_to LIST
    assert_nil flash[:package_error], "signed out: the list asks to sign in"

    at_sample_time do
      sign_in
      post "#{LIST}/#{other.id}"
      assert_redirected_to LIST
      assert_equal "That package isn't on offer any more.", flash[:package_error]

      # Paused while the list was open.
      Package.create!(coach_profile: coach, sport: tennis, hours: 5, price_cents: 50_000)
      @package.update!(status: "paused")
      post "#{LIST}/#{@package.id}"
      assert_redirected_to LIST
      follow_redirect!
      assert_equal "That package isn't on offer any more.", css_select(".web-error[role=alert]").sole.text.strip
      assert_equal [ "5 hours of tennis" ], css_select("section.web-offer h2").map { _1.text.strip }
      @package.update!(status: "active")

      stop(lisa)
      post "#{LIST}/#{@package.id}"
      assert_redirected_to LIST
      assert_equal Copy.refusal("account_stopped"), flash[:package_error]
      get LIST
      assert_equal Copy.refusal("account_stopped"), css_select(".web-error[role=alert]").sole.text.strip
      assert_empty css_select("section.web-offer")

      delete "/auth"
      sign_in users(:daniel)
      post "#{LIST}/#{@package.id}"
      assert_redirected_to LIST
      assert_equal "That package isn't on offer any more.", flash[:package_error]
    end
    assert_empty links
  end

  test "with nothing on offer the list says so and offers a lesson; the coach sees their own without buttons" do
    at_sample_time do
      sign_in users(:daniel)
      get LIST
    end
    assert_equal "Your packages", css_select("header.web-head h1").sole.text.strip
    assert_equal "Your booking page", css_select("header.web-head a.web-head-back").sole.text.strip
    assert_includes css_select("header.web-head").sole.text, PackageLinks::Offered::OWN_LINE
    assert_equal [ "10 hours of tennis" ], css_select("section.web-offer h2").map { _1.text.strip }
    assert_empty css_select("section.web-offer form, section.web-offer a.web-button, .web-actions")

    delete "/auth"
    @package.update!(status: "paused")
    at_sample_time { get LIST }
    assert_response :ok
    assert_equal "Daniel has no packages on offer right now.", css_select(".web-empty .web-empty-text").sole.text.strip
    book = css_select(".web-detail > a.web-button").sole
    assert_equal [ PAGE, "Book a lesson with Daniel" ], [ book["href"], book.text.strip ]
    assert_empty css_select("section.web-offer")
  end

  test "a coach whose account is switched off has no list, and nothing of theirs can be picked" do
    at_sample_time { sign_in }
    users(:daniel).update_columns(switched_off_at: Time.current)
    at_sample_time { get LIST }
    assert_response :not_found
    post "#{LIST}/#{@package.id}"
    assert_response :not_found
    assert_empty links
  end

  test "someone who hasn't given their WhatsApp number is asked first, and comes back to the list" do
    lisa.update!(whatsapp_number: nil)
    at_sample_time do
      sign_in return_to: LIST
      get LIST
      assert_equal LIST, css_select("input[name=return_to]").first["value"]
      assert_empty css_select("section.web-offer")
      post "#{LIST}/#{@package.id}"
      assert_redirected_to LIST
    end
    assert_empty links
  end

  test "Daniel's list of links sent leaves out a link Lisa made herself until she buys through it" do
    at_sample_time do
      sign_in
      link = pick
      assert_empty Coach::PackageLinks.new(coach, now: Time.current).call

      post "/p/#{link.display_code}/buy"
      listed = Coach::PackageLinks.new(coach, now: Time.current).call.sole
      assert_equal [ link.id, "Lisa Moh", "bought", "Bought Sat 12 Dec for S$955" ], listed.values_at(:id, :student, :status, :line)
      assert_equal "Bought Sat 12 Dec 2026 for S$955", Coach::PackageLinks.new(coach, now: t("2027-01-02 09:00")).call.sole[:line]
    end
  end
end
