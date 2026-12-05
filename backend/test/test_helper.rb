ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Add more helper methods to be used by all tests here...

    # Reads "YYYY-MM-DD HH:MM" as Singapore time, e.g. t("2026-12-12 09:00").
    def t(text)
      ActiveSupport::TimeZone["Asia/Singapore"].parse(text)
    end
  end
end

module ApiTestHelper
  # Signs a fixture user in with the test-only password and returns the API token.
  def sign_in(fixture_name, password: "correct-horse")
    post "/api/v1/sessions", params: { email: users(fixture_name).email, password: password }, as: :json
    response.parsed_body.fetch("token")
  end

  def bearer(token)
    { "Authorization" => "Bearer #{token}" }
  end
end

class ActionDispatch::IntegrationTest
  include ApiTestHelper
end
