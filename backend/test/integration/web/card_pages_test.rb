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

  test "Lisa adds a card: the form starts, Airwallex checks the card, and the page shows it" do
    with_payments do |fake|
      at_sample_time do
        sign_in_lisa
        get "/account/card"
        assert_includes response.body, "Add a card"
        assert_includes response.body, "Nothing is taken when you add a card"
        assert_includes response.body, "HiCoach never sees your card number"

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
end
