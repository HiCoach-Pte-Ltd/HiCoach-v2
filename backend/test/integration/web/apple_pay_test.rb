require "test_helper"
require "minitest/mock"

# Apple Pay in Airwallex's form on the student pages, and the file Apple checks the address with.
class WebApplePayTest < ActionDispatch::IntegrationTest
  DOMAIN_FILE = "/.well-known/apple-developer-merchantid-domain-association".freeze

  def lisa = users(:lisa)

  def with_apple_pay
    was = ENV["AIRWALLEX_APPLE_PAY"]
    ENV["AIRWALLEX_APPLE_PAY"] = "1"
    yield
  ensure
    ENV["AIRWALLEX_APPLE_PAY"] = was
  end

  def card_page
    with_payments do
      travel_to(t("2026-12-12 08:45")) do
        post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/account/card" }
        get "/account/card"
        assert_response :ok
      end
    end
    response.body
  end

  test "the card form offers cards only until Apple Pay is switched on" do
    body = card_page
    assert_includes body, 'methods: ["card"],'
    assert_not_includes body, "applepay"
  end

  test "the card form opens empty, not on the card already saved" do
    assert_includes card_page, 'savedPaymentMethod: { displayMode: "never" }'
  end

  test "switched on, the card form offers Apple Pay first, for cards from Singapore, with nothing taken yet" do
    body = with_apple_pay { card_page }
    assert_includes body, 'methods: ["applepay", "card"], applePayRequestOptions: {"countryCode":"SG","supportedCountries":["SG"],' \
                          '"totalPriceLabel":"HiCoach","totalPriceType":"pending","buttonType":"pay"},'
  end

  test "Apple Pay stays off while payments are off" do
    with_apple_pay { assert_not Payments.apple_pay? }
  end

  test "Apple gets the file as it is once it is there, signed out, and not found before" do
    Dir.mktmpdir do |dir|
      file = Pathname(dir).join("file")
      Web::ApplePayController.stub(:file, file) do
        get DOMAIN_FILE
        assert_response :not_found

        file.write("7B227073704964\n")
        get DOMAIN_FILE
        assert_response :ok
        assert_equal "7B227073704964\n", response.body
        assert_equal "application/octet-stream", response.media_type
      end
    end
  end

  # Airwallex's file for the sandbox (staging.md, "Apple Pay"), which Apple rejects if a single character changes.
  test "the file in the repository is Airwallex's, unchanged" do
    get DOMAIN_FILE
    assert_response :ok
    assert_equal "c00d5824a5b2b30dad4fa7a20f35f8568711890df5beaed86a83f922364f5bb2", Digest::SHA256.hexdigest(response.body)
  end
end
