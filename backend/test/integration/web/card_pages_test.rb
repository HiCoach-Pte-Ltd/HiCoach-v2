require "test_helper"

# "Your card", hicoach.app/account/card: adding the card lessons are paid with.
class WebCardPagesTest < ActionDispatch::IntegrationTest
  def lisa = users(:lisa)
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)

  def sign_in_lisa
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/account/card" }
  end

  test "signed out, the page signs in back to itself with the way back to the class" do
    with_payments do
      get "/account/card", params: { return_to: "/g/K7QM4-XP2RD" }
      assert_select "form[action='/auth/password'] input[name=return_to][value=?]", "/account/card?return_to=%2Fg%2FK7QM4-XP2RD"
      post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/account/card?return_to=%2Fg%2FK7QM4-XP2RD" }
      assert_redirected_to "/account/card?return_to=%2Fg%2FK7QM4-XP2RD"
    end
  end

  test "there is no card page while payments are off" do
    get "/account/card"
    assert_response :not_found
    post "/account/card/setup", as: :json
    assert_response :not_found
  end

  test "signed out, the page asks to sign in and is kept private" do
    with_payments do
      get "/account/card"
      assert_response :ok
      assert_includes response.body, "Sign in to add yours, or to pay for a lesson."
      assert_not_includes response.body, "card-start"
      assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]

      post "/account/card/setup", as: :json
      assert_response :forbidden
      post "/account/card", params: { intent_id: "int_1" }, as: :json
      assert_response :forbidden
    end
  end

  test "the message the card form's script shows keeps its apostrophe" do
    with_payments do
      at_sample_time do
        sign_in_lisa
        get "/account/card"
        assert_includes response.body, %(var sorry = "Cards can\\'t be added right now. Try again in a minute.";)
        assert_not_includes response.body, "&#39;"
      end
    end
  end

  test "Lisa adds a card: the form starts, Airwallex checks the card, and the page shows it" do
    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        get "/account/card"
        assert_includes response.body, "Add a card"
        assert_includes response.body, %(data-busy="Opening the card form")
        assert_includes response.body, "Nothing is taken when you add a card"
        assert_includes response.body, "HiCoach never sees your card number"
        assert_includes response.body, "Only cards issued in Singapore are taken."

        post "/account/card/setup", as: :json
        assert_response :ok
        setup = response.parsed_body
        assert_equal %w[client_secret currency env intent_id], setup.keys.sort
        assert_equal "SGD", setup["currency"]

        fake.complete_setup(setup["intent_id"])
        post "/account/card", params: { intent_id: setup["intent_id"] }, as: :json
        assert_response :ok
        assert_equal "Visa ending 4242", response.parsed_body["card"]

        get "/account/card"
        assert_includes response.body, "Visa ending 4242"
        assert_includes response.body, "12/30"
        assert_includes response.body, "Use a different card"
      end
    end
    assert_equal 1, lisa.payment_cards.active.count
  end

  test "the finished form's check can be sent again after its answer was lost: the same card, saved once" do
    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        post "/account/card/setup", as: :json
        intent = response.parsed_body["intent_id"]
        fake.complete_setup(intent)
        2.times do
          post "/account/card", params: { intent_id: intent }, as: :json
          assert_response :ok
        end
      end
    end
    assert_equal 1, lisa.payment_cards.count
  end

  test "without JavaScript the page says what adding a card needs, and shows no button that does nothing" do
    with_payments do
      at_sample_time do
        sign_in_lisa
        get "/account/card"
      end
    end
    assert_select "noscript", text: "To add a card, turn on JavaScript in your browser."
    assert_select "#card-start[hidden]", 1
  end

  # Chloe's lesson on Thu 10 Dec, paid by Lisa, whose card was declined after it: S$80 owed.
  def owed_lesson
    lesson = create_confirmed(learner: :chloe, payer: lisa, status: "completed",
                              starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
  end

  test "Home says what is owed and leads here, only while payments are on, and not once it is paid" do
    owed = owed_lesson
    travel_to(t("2026-12-12 08:45")) do
      with_payments do
        post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/home" }
        get "/home"
        assert_select ".web-ask h2", "S$80 to pay"
        assert_select ".web-ask p", "You can't book another lesson until this is paid."
        assert_select ".web-ask a[href='/account/card']", "See what's owed"
      end
      get "/home"
      assert_select "#home-owed", 0
      owed.update!(paid_at: Time.current)
      with_payments { get "/home" }
      assert_select "#home-owed", 0
    end
  end

  test "the lesson's own page says it isn't paid and leads here, for the one who pays and until it is paid" do
    owed = owed_lesson
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    ParentLinks.accept(ParentLinks.create(lisa, learners(:chloe), now: Time.current), tom, now: Time.current)
    page = "/home/lessons/#{owed.lesson_id}"
    at_sample_time do
      with_payments do
        post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: page }
        get page
        assert_select ".web-alert p", "This lesson isn't paid yet: your card was declined. Pay it on Your card."
        assert_select ".web-alert a[href='/account/card']", "See what's owed"
        owed.update!(paid_at: Time.current)
        get page
        assert_select ".web-alert", 0
        owed.update!(paid_at: nil)
        assert_nil Student::LessonPage.new(owed.lesson, tom, now: Time.current).owed_line
      end
    end
  end

  test "a lesson that isn't paid for is shown, and Pay now pays it with the saved card" do
    give_card(lisa)
    owed = owed_lesson
    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        get "/account/card"
        assert_includes response.body, "S$80 for Chloe&#39;s lesson on"
        assert_includes response.body, "Thu 10 Dec, 10:00 am isn&#39;t paid: your card was declined."
        assert_select "section.web-ask .web-hint", text: "You can't book another lesson until this is paid. Pay now with your card, " \
                                                         "or use a different card: it is taken from the card you add."
        assert_includes response.body, "Pay S$80 now"
        assert_not_includes response.body, "Nothing is taken when you add a card"

        post "/account/card/pay"
        assert_redirected_to "/account/card"
        follow_redirect!
        assert_select ".web-notice[role=status]", "S$80 paid. Thank you."
        assert_not_includes response.body, "Pay S$80 now"
        assert_includes response.body, "Nothing is taken when you add a card"
      end
      assert_equal t("2026-12-12 08:45"), owed.reload.paid_at
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal 7612, coach_profiles(:daniel).coach_earnings.find_by!(lesson: owed.lesson).amount_cents
    end
  end

  test "Pay now with a card that is declined again says so, and it stays owed" do
    give_card(lisa)
    owed = owed_lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      at_sample_time do
        sign_in_lisa
        post "/account/card/pay"
        follow_redirect!
        assert_includes response.body, "go through. Try a different card."
        assert_includes response.body, "Pay S$80 now"
      end
      assert_nil owed.reload.paid_at
      assert_empty fake.captured

      fake.decline_with = nil
      fake.down = true
      at_sample_time do
        post "/account/card/pay"
        follow_redirect!
        assert_includes response.body, "be checked right now. Try again in a minute."
      end
      assert_nil owed.reload.paid_at
    end
  end

  test "a lesson HiCoach paid the coach for while Lisa's account was off: once it is on again she sees it, and Pay now pays it" do
    give_card(lisa)
    StaffMember.create!(email: "nina@hicoach.app", user: users(:nina), approves_payouts: true)
    with_payments do |fake|
      travel_to t("2026-12-10 08:00")
      lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
      CardHoldsJob.perform_now
      travel_to t("2026-12-10 11:05")
      Admin::AccountSwitches.off(lisa, reason: "Card fraud reported by her bank", by: users(:nina), now: Time.current)
      SwitchedOff.cover(lesson, by: users(:nina), now: Time.current)
      # The hold is gone by the time the account is switched on again.
      Payments::ReleaseHold.new(lesson.card_payments.sole, now: Time.current).call
      Admin::AccountSwitches.on(lisa, by: users(:nina), now: Time.current)

      at_sample_time do
        sign_in_lisa
        get "/account/card"
        assert_includes response.body, "S$80 for Chloe&#39;s lesson on"
        assert_includes response.body, "Thu 10 Dec, 10:00 am isn&#39;t paid: it wasn&#39;t charged at the time."
        assert_select "section.web-ask .web-hint", text: /\AYou can't book another lesson until this is paid\./

        post "/account/card/pay"
        follow_redirect!
        assert_select ".web-notice[role=status]", "S$80 paid. Thank you."
      end
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_equal [ 7612 ], CoachEarning.where(lesson: lesson).pluck(:amount_cents), "Daniel was paid once, by HiCoach"
    end
  end

  test "adding a card pays what is owed at once" do
    owed = owed_lesson
    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        get "/account/card"
        assert_includes response.body, "It is taken from the card you add."
        assert_not_includes response.body, "Pay S$80 now"

        post "/account/card/setup", as: :json
        intent = response.parsed_body["intent_id"]
        fake.complete_setup(intent)
        post "/account/card", params: { intent_id: intent, return_to: "/l/K7QM4-XP2RD" }, as: :json
        assert_response :ok
        # This page again, which says what was taken, before the way back to the booking.
        assert_equal "/account/card?return_to=%2Fl%2FK7QM4-XP2RD", response.parsed_body["next"]
        get response.parsed_body["next"]
        assert_select ".web-notice[role=status]", "S$80 paid. Thank you."
        assert_select ".web-notice", text: "Your card is saved.", count: 0
      end
      assert owed.reload.paid?
      assert_equal [ 8000 ], fake.captured.map(&:last)
    end
  end

  # Opens the card form and finishes it; returns where the page goes next.
  def add_card(fake, **params)
    post "/account/card/setup", as: :json
    intent = response.parsed_body["intent_id"]
    fake.complete_setup(intent, last4: "1111")
    post "/account/card", params: { intent_id: intent, **params }, as: :json
    assert_response :ok
    response.parsed_body["next"]
  end

  test "a card added with nothing owed is said to be saved, here or on the page that sent the person" do
    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        assert_equal "/account/card", add_card(fake)
        get "/account/card"
        assert_select ".web-notice[role=status]", "Your card is saved."
        assert_equal "/daniel-reyes?length=60", add_card(fake, return_to: "/daniel-reyes?length=60")
        assert_equal "/account/card", add_card(fake, return_to: "https://elsewhere.example/")
      end
    end
  end

  test "back on the lesson link, package or class it was added for, the card is said to be saved, and the link that nothing is booked yet" do
    coach = coach_profiles(:daniel)
    params = ActionController::Parameters.new(
      student: { learner_id: learners(:chloe).id, payer_id: lisa.id }, starts_at: "2026-12-16T08:00:00+08:00",
      duration_minutes: 60, repeats: false, place_chosen_by: "coach", location_name: "Condo court", court_booker: "coach"
    )
    CoachSport.find_or_create_by!(coach_profile: coach, sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    CoachStudent.find_or_create_by!(coach_profile: coach, payer: lisa, learner: learners(:chloe)) { _1.joined_on = Date.new(2026, 9, 1) }
    link = at_sample_time { LessonLinks::Create.new(coach, params, now: Time.current).call }
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    package_link = PackageLink.create!(coach_profile: coach, package: package, payer: lisa, learner: learners(:chloe))
    group_class = at_sample_time do
      GroupClasses::Create.new(coach, ActionController::Parameters.new(
        starts_at: "2026-12-17T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
        min_students: 1, title: "Clinic", rates: [ { students: 1, hourly_rate_cents: 8000 }, { students: 2, hourly_rate_cents: 5000 } ]
      ), now: Time.current).call
    end

    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        { "/l/#{link.display_code}" => "Your card is saved. Accept the lesson below to book it.",
          "/p/#{package_link.display_code}" => "Your card is saved.",
          "/g/#{group_class.display_code}" => "Your card is saved." }.each do |page, words|
          get add_card(fake, return_to: page)
          assert_select ".web-notice[role=status]", words
          get page
          assert_select ".web-notice[role=status]", 0
        end
      end
    end
  end

  test "a new card that is declined for what is owed says so, and the new card is the one shown" do
    give_card(lisa)
    owed = owed_lesson
    with_payments do |fake|
      fake.decline_with = "issuer_declined"
      at_sample_time do
        sign_in_lisa
        get add_card(fake)
        assert_select ".web-error[role=alert]", "That payment didn't go through. Try a different card."
        assert_select ".web-fact dt", text: "Visa ending 1111"
        assert_select "section.web-ask h2", text: "S$80 to pay"
      end
      assert_nil owed.reload.paid_at
      assert_empty fake.captured
    end
  end

  test "a new card whose bank wants to approve what is owed goes to the approval, and the owed line says so afterwards" do
    give_card(lisa)
    owed = owed_lesson
    with_payments do |fake|
      fake.needs_action = true
      at_sample_time do
        sign_in_lisa
        assert_equal "/account/pay/#{owed.lesson_id}?return_to=%2Faccount%2Fcard", add_card(fake)
        # Not now: the line's reason is this card's, no longer the first one's.
        get "/account/card"
        assert_select "section.web-ask p", text: /isn't paid: your bank wanted you to approve the payment\./
        assert_select "section.web-ask a", text: "Approve it with your bank"

        fake.needs_action = false
        fake.decline_with = "issuer_declined"
        post "/account/card/pay"
        follow_redirect!
        assert_select "section.web-ask p", text: /isn't paid: your card was declined\./
      end
    end
  end

  test "when Airwallex can't be reached for what is owed, the card is still saved and the page says to try again" do
    owed_lesson
    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        fake.define_singleton_method(:create_payment) { |**| raise Payments::Unavailable, "down" }
        get add_card(fake)
        assert_select ".web-error[role=alert]", Copy.refusal("card_hold_unavailable")
        assert_select ".web-fact dt", text: "Visa ending 1111"
      end
    end
  end

  test "Pay now with a card Airwallex itself refuses says to try a different one" do
    owed_lesson
    give_card(users(:lisa))
    refused = ->(*, **) { raise Payments::Unavailable.new("refused", status: 404, code: "resource_not_found") }
    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        fake.stub(:confirm_hold, refused) { post "/account/card/pay" }
        follow_redirect!
        assert_select ".web-error[role=alert]", "That payment didn't go through. Try a different card."
        assert_select "button#card-start", "Use a different card"
      end
    end
  end

  test "paying needs a sign-in, and isn't there while payments are off" do
    post "/account/card/pay"
    assert_response :not_found
    with_payments do
      post "/account/card/pay"
      assert_response :forbidden
    end
  end

  test "a card issued outside Singapore isn't saved, and the page says why" do
    with_payments do |fake|
      sign_in_lisa
      post "/account/card/setup", as: :json
      intent = response.parsed_body["intent_id"]
      fake.complete_setup(intent, issuer_country: "MY")
      post "/account/card", params: { intent_id: intent }, as: :json
      assert_response :unprocessable_entity
      assert_equal "HiCoach only takes cards issued in Singapore. Use a card from a Singapore bank.", response.parsed_body["error"]
      assert_equal 0, PaymentCard.count
    end
  end

  test "a card the form didn't finish isn't saved, and the page says why" do
    with_payments do
      sign_in_lisa
      post "/account/card/setup", as: :json
      post "/account/card", params: { intent_id: response.parsed_body["intent_id"] }, as: :json
      assert_response :unprocessable_entity
      assert_equal Copy.refusal("card_not_saved"), response.parsed_body["error"]
      assert_equal 0, PaymentCard.count
    end
  end

  test "when Airwallex can't be reached the page says to try again" do
    with_payments do |fake|
      sign_in_lisa
      fake.down = true
      post "/account/card/setup", as: :json
      assert_response :service_unavailable
      assert_equal Copy.refusal("card_unavailable"), response.parsed_body["error"]
    end
  end

  test "the page goes back to the booking it came from, and nowhere else" do
    with_payments do
      sign_in_lisa
      get "/account/card", params: { return_to: "/l/K7QM4-XP2RD" }
      assert_includes response.body, 'data-return="/l/K7QM4-XP2RD"'
      assert_includes response.body, "Back to your booking"

      get "/account/card", params: { return_to: "https://elsewhere.example/l/K7QM4" }
      assert_includes response.body, 'data-return=""'
      assert_not_includes response.body, "elsewhere.example"
      assert_not_includes response.body, "Back to your booking"
    end
  end

  test "from a lesson, class or package link the card form opens by itself, unless a card is saved, something is owed or nobody is signed in" do
    opens = lambda do |path|
      get "/account/card", params: { return_to: path }
      assert_response :ok
      css_select("#card-start[data-opens]").any?
    end
    with_payments do
      at_sample_time do
        assert_not opens.("/l/K7QM4-XP2RD")
        sign_in_lisa
        assert_equal [ true, true, true, false, false ], [ "/l/K7QM4-XP2RD", "/g/K7QM4-XP2RD?week=2026-12-16", "/p/K7QM4-XP2RD", "/home", "https://elsewhere.example/l/K7QM4" ].map(&opens)
        card = give_card(lisa)
        assert_not opens.("/l/K7QM4-XP2RD"), "she has a card"
        card.update!(expiry_year: 2025)
        assert opens.("/l/K7QM4-XP2RD"), "it has expired"
        owed_lesson
        assert_not opens.("/l/K7QM4-XP2RD"), "she pays what she owes first"
      end
    end
  end

  test "the way back names the place it goes to" do
    with_payments do
      sign_in_lisa
      { "/g/K7QM4-XP2RD" => "Back to the class", "/g/K7QM4-XP2RD?week=2026-12-16" => "Back to the class",
        "/p/K7QM4-XP2RD" => "Back to the package", "/home" => "Home", "/daniel-reyes?length=60" => "Back to your booking" }.each do |path, label|
        get "/account/card", params: { return_to: path }
        assert_select ".web-head-back[href=?]", path, text: label
      end
    end
  end

  test "where a package can be paid by PayNow too, the card page doesn't say packages are paid by card" do
    with_paynow do
      at_sample_time do
        sign_in_lisa
        get "/account/card", params: { return_to: "/p/K7QM4-XP2RD" }
        assert_not_includes response.body, "Packages are paid by card"
        assert_includes response.body, "Add your card once and it is used for every lesson you book, and for each package you pay for by card."
      end
    end
  end

  test "someone who came from a package reads about the package, and once what they owe is paid goes back to it" do
    owed = owed_lesson
    package = "/p/K7QM4-XP2RD?auto_renew=0"
    with_payments do
      at_sample_time do
        sign_in_lisa
        get "/account/card", params: { return_to: package }
        assert_select ".web-head-back[href='#{package}']", text: "Back to the package"
        assert_includes response.body, "Packages are paid by card. Add yours once and it is used for every package you buy and lesson you book."

        give_card(lisa)
        post "/account/card/pay", params: { return_to: package }
        assert_redirected_to "/account/card?#{{ return_to: package }.to_query}"
        follow_redirect!
        assert_select ".web-notice", text: "S$80 paid. Thank you."
        assert_select ".web-card-page a.web-button[href='#{package}']", text: "Back to the package"
        get "/account/card", params: { return_to: package }
        assert_select ".web-card-page a.web-button", count: 0
      end
    end
    assert owed.reload.paid?
  end

  test "a payment the bank must approve on the way comes back to the card page, which still knows the package" do
    owed_lesson
    give_card(lisa)
    with_payments do |fake|
      fake.needs_action = true
      at_sample_time do
        sign_in_lisa
        post "/account/card/pay", params: { return_to: "/p/K7QM4-XP2RD" }
        assert_match %r{\A/account/pay/}, URI(response.location).path
        follow_redirect!
        assert_select "#pay-start[data-return='/account/card?return_to=%2Fp%2FK7QM4-XP2RD']"

        # Another card pays what is owed, and says so with the way back to the package.
        fake.needs_action = false
        get add_card(fake, return_to: "/p/K7QM4-XP2RD")
        assert_select ".web-notice", text: "S$80 paid. Thank you."
        assert_select ".web-card-page a.web-button[href='/p/K7QM4-XP2RD']", text: "Back to the package"
      end
    end
  end

  test "each way to pay what is owed keeps the way back to the package: Pay now, a card that can't be checked, and the bank's approval" do
    package = "/p/K7QM4-XP2RD"
    here = "/account/card?#{{ return_to: package }.to_query}"
    give_card(lisa)
    owed = owed_lesson
    owed.update!(reason: "needs_approval")
    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        get here
        assert_select "form[action='/account/card/pay'] input[name=return_to][value=?]", package
        assert_select "section.web-ask a[href=?]", "/account/pay/#{owed.lesson_id}?#{{ return_to: here }.to_query}", text: "Approve it with your bank"
        fake.down = true
        post "/account/card/pay", params: { return_to: package }
        assert_redirected_to here
      end
    end
  end

  test "a card found from before while something is owed: this page again, with Pay now and not the way on" do
    owed_lesson
    package = "/p/K7QM4-XP2RD"
    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        post "/account/card/setup", as: :json
        fake.complete_setup(response.parsed_body["intent_id"])
        post "/account/card/setup", as: :json
        assert_equal "/account/card", URI(response.parsed_body["next"].to_s).path
        get "/account/card", params: { return_to: package }
        assert_select ".web-notice[role=status]", "Your card is saved."
        assert_select "button", "Pay S$80 now"
        assert_select ".web-card-page a.web-button", 0
        assert_empty fake.captured
      end
    end
  end

  test "a lesson and a package's credit are owed: Pay now says and takes the lesson's money alone, as the credit is paid another way" do
    give_card(lisa)
    lesson = owed_lesson
    package = Package.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hours: 10, price_cents: 95_500)
    purchase = PackagePurchase.create!(package: package, coach_profile: package.coach_profile, sport: package.sport, payer: lisa, hours: 10,
                                       price_cents: 95_500, expiry_weeks: 52, payout: "upfront", status: "paid", paid_at: t("2026-12-01 09:00"))
    credit = UnpaidCharge.create!(package_purchase: purchase, payer: lisa, amount_cents: 36_604, reason: "package_disputed")
    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        get "/account/card"
        assert_select "section.web-ask h2", "S$446.04 to pay"
        assert_select "form[action='/account/card/pay'] button", "Pay S$80 now"
        post "/account/card/pay", params: { shown_cents: css_select("form[action='/account/card/pay'] input[name=shown_cents]").sole["value"] }
        assert_equal [ 8000 ], fake.captured.map(&:last)
      end
    end
    assert_equal [ true, false ], [ lesson.reload.paid?, credit.reload.paid? ]
  end

  test "a class's payment that didn't go through leads to the class's page" do
    card = give_card(lisa)
    group_class = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), capacity: 4, min_students: 1, title: "Clinic",
                                     starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"), location_name: "Kallang Tennis Centre",
                                     cancellation_window_hours: 24, rates: (1..4).to_h { [ _1.to_s, 6000 ] })
    place = group_class.places.create!(learner: learners(:chloe), payer: lisa, status: "cancelled")
    CardPayment.create!(group_class_place: place, payer: lisa, payment_card: card, amount_cents: 6000, status: "failed",
                        failure_code: "issuer_declined", settled_at: t("2026-12-11 10:00"))
    with_payments do
      at_sample_time do
        sign_in_lisa
        get "/account/card"
        see = css_select("#card-failed ~ p a").sole
        assert_equal "See the class", see.text
        get see["href"]
        assert_response :ok
        assert_select "h1", /Clinic/
      end
    end
  end

  test "an expired card is shown as expired" do
    give_card(lisa, expiry_month: 11, expiry_year: 2026)
    with_payments do
      at_sample_time do
        sign_in_lisa
        get "/account/card"
      end
      assert_includes response.body, "This card has expired"
      assert_includes response.body, "11/26"
    end
  end

  test "an expired card says what is at stake here and on Home, only while something booked is still to be held on it" do
    card = give_card(lisa, expiry_month: 11, expiry_year: 2026)
    Lesson.where(payer: lisa).update_all(status: "completed")
    safe = "This card has expired. Add a new one to keep booking lessons."
    risky = "This card has expired. Add a new one, or your booked lessons may be cancelled."
    says = lambda do |line|
      get "/account/card"
      assert_select "p.web-error[role=alert]", text: line
      get "/home"
      assert_select "#home-card-expired", count: line == risky ? 1 : 0
    end
    with_payments do
      at_sample_time do
        sign_in_lisa
        says.call(safe)

        lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2027-01-06 10:00"), ends_at: t("2027-01-06 11:00"))
        says.call(risky)
        assert_select ".web-ask p", text: "Add a new one, or your booked lessons may be cancelled."
        assert_select ".web-ask a[href='/account/card']", text: "Change your card"

        # Credit pays for it all; then the money is held already.
        lesson.update!(reserved_credit_minutes: 60)
        says.call(safe)
        lesson.update!(reserved_credit_minutes: 0)
        held = CardPayment.create!(lesson: lesson, payer: lisa, payment_card: card, amount_cents: 8000, status: "held", held_at: Time.current)
        says.call(safe)
        held.update!(status: "released", settled_at: Time.current)
        says.call(risky)

        card.update!(expiry_year: 2030)
        get "/home"
        assert_select "#home-card-expired", count: 0
      end
    end
  end

  # The look of the drawings (design/student, Card, Card-none, Card-owed; the student pages' look, piece 6b).
  test "signed out, the band has the page's name and no way back, and the sign-in box" do
    with_payments { get "/account/card" }
    assert_select ".web-head h1", text: "Your card"
    assert_select ".web-head-back", count: 0
    assert_select ".web-sign-in-box h2", text: "Sign in"
  end

  test "with no card, the way back goes to Account and Add a card is the one primary button" do
    with_payments do
      at_sample_time do
        sign_in_lisa
        get "/account/card"
      end
    end
    assert_select ".web-head-back[href='/account']", text: "Account"
    assert_select "button#card-start.web-button:not(.web-button-secondary)", text: "Add a card"
    assert_select ".web-facts", count: 0
  end

  test "a card is the drawing's one fact row, and Use a different card the quiet button" do
    give_card(lisa)
    with_payments do
      at_sample_time do
        sign_in_lisa
        get "/account/card", params: { return_to: "/l/K7QM4-XP2RD" }
      end
    end
    assert_select ".web-head-back[href='/l/K7QM4-XP2RD']", text: "Back to your booking"
    assert_select ".web-facts .web-fact dt", text: "Visa ending 4242"
    assert_select ".web-facts .web-fact dd", text: "Expires 12/30"
    assert_select "button#card-start.web-button-secondary", text: "Use a different card"
  end

  test "what is owed is the amber box: the total as its heading, the line, and Pay now" do
    give_card(lisa)
    owed_lesson
    with_payments do
      at_sample_time do
        sign_in_lisa
        get "/account/card"
      end
    end
    assert_select "section.web-ask h2", text: "S$80 to pay"
    assert_select "section.web-ask p", text: /S\$80 for Chloe's lesson on Thu 10 Dec, 10:00 am isn't paid: your card was declined\./
    assert_select "section.web-ask form[action='/account/card/pay'] button.web-button", text: "Pay S$80 now"
  end

  test "the answer about a card was lost: opening the page again shows the card, and nothing is asked twice" do
    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        post "/account/card/setup", as: :json
        fake.complete_setup(response.parsed_body["intent_id"])
        get "/account/card"
        assert_includes response.body, "Visa ending 4242"
        assert_includes response.body, "Use a different card"
        assert_equal 1, lisa.payment_cards.count
      end
    end
  end

  test "the page was still open: Add a card finds the card and opens no form" do
    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        post "/account/card/setup", as: :json
        fake.complete_setup(response.parsed_body["intent_id"])
        post "/account/card/setup", as: :json
        assert_equal({ "saved" => true, "next" => nil }, response.parsed_body)
        get "/account/card"
        assert_includes response.body, "Your card is saved."
      end
    end
  end

  test "Airwallex can't be asked: the page opens as before" do
    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        post "/account/card/setup", as: :json
        fake.down = true
        get "/account/card"
        assert_response :ok
        assert_includes response.body, "Add a card"
      end
    end
  end
end
