require "test_helper"

# "Your card", hicoach.app/account/card: adding the card lessons are paid with.
class WebCardPagesTest < ActionDispatch::IntegrationTest
  def lisa = users(:lisa)
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)

  def sign_in_lisa
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/account/card" }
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
      assert_includes response.body, "Sign in to add yours"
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

  test "a lesson that isn't paid for is shown, and Pay now pays it with the saved card" do
    give_card(lisa)
    owed = owed_lesson
    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        get "/account/card"
        assert_includes response.body, "S$80 for your lesson on"
        assert_includes response.body, "Thu 10 Dec, 10:00 am isn&#39;t paid: your card was declined."
        assert_select "section.web-ask .web-hint", text: "You can't book another lesson until this is paid. Pay now with your card, " \
                                                         "or use a different card: it is taken from the card you add."
        assert_includes response.body, "Pay S$80 now"
        assert_not_includes response.body, "Nothing is taken when you add a card"

        post "/account/card/pay"
        assert_redirected_to "/account/card"
        follow_redirect!
        assert_includes response.body, "Paid. Thank you."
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
        assert_includes response.body, "S$80 for your lesson on"
        assert_includes response.body, "Thu 10 Dec, 10:00 am isn&#39;t paid: it wasn&#39;t charged at the time."
        assert_select "section.web-ask .web-hint", text: /\AYou can't book another lesson until this is paid\./

        post "/account/card/pay"
        follow_redirect!
        assert_includes response.body, "Paid. Thank you."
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
        post "/account/card", params: { intent_id: intent }, as: :json
        assert_response :ok
      end
      assert owed.reload.paid?
      assert_equal [ 8000 ], fake.captured.map(&:last)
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
        assert_select ".web-notice", text: "Paid. Thank you."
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
    assert_select "section.web-ask p", text: /S\$80 for your lesson on Thu 10 Dec, 10:00 am isn't paid: your card was declined\./
    assert_select "section.web-ask form[action='/account/card/pay'] button.web-button", text: "Pay S$80 now"
  end
end
