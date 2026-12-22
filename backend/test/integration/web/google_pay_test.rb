require "test_helper"

# Google Pay in Airwallex's form on "Your card". The lesson and package pages are in their own tests.
class WebGooglePayTest < ActionDispatch::IntegrationTest
  def with_env(settings)
    was = settings.keys.index_with { ENV[_1] }
    ENV.update(settings)
    yield
  ensure
    ENV.update(was)
  end

  def card_page
    with_payments do
      travel_to(t("2026-12-12 08:45")) do
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/account/card" }
        get "/account/card"
        assert_response :ok
      end
    end
    response.body
  end

  test "Google Pay has its own switch: Apple Pay's doesn't turn it on" do
    body = with_env("AIRWALLEX_APPLE_PAY" => "1", "AIRWALLEX_GOOGLE_PAY" => nil) { card_page }
    assert_includes body, 'methods: ["applepay", "card"], applePayRequestOptions'
    assert_no_match(/googlepay/i, body)
  end

  test "switched on, the card form offers Google Pay, for cards from Singapore, with nothing taken yet" do
    body = with_env("AIRWALLEX_GOOGLE_PAY" => "1") { card_page }
    assert_includes body, 'methods: ["googlepay", "card"], googlePayRequestOptions: {"countryCode":"SG",' \
                          '"allowedIssuerCountryCodes":["SG"],"merchantInfo":{"merchantName":"HiCoach"},' \
                          '"totalPriceStatus":"NOT_CURRENTLY_KNOWN","buttonType":"pay"},'
    assert_no_match(/applepay/i, body)
  end

  test "with both on, both are offered above the card boxes, each with its own sheet" do
    body = with_env("AIRWALLEX_APPLE_PAY" => "1", "AIRWALLEX_GOOGLE_PAY" => "1") { card_page }
    assert_includes body, 'methods: ["applepay", "googlepay", "card"],'
    assert_includes body, 'googlePayRequestOptions: {"countryCode":"SG"'
    assert_includes body, 'applePayRequestOptions: {"countryCode":"SG"'
  end

  test "Google Pay stays off while payments are off" do
    with_env("AIRWALLEX_GOOGLE_PAY" => "1") { assert_not Payments.google_pay? }
  end
end
