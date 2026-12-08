# Card payments through Airwallex (spec, "Fees and payments"). The keys are AIRWALLEX_CLIENT_ID and
# AIRWALLEX_API_KEY; without them payments are off and the student pages work as before payments
# were built. Airwallex's test environment is used unless AIRWALLEX_LIVE is "1", so a missing
# setting can never charge a real card. Tests put Payments::Fake in place of the gateway.
#
# A gateway answers:
#   env                        -> "sandbox" or "prod", for Airwallex's card form in the browser
#   create_customer(user)      -> Airwallex's id for this login
#   card_setup(customer_id)    -> CardSetup: a zero-amount payment the card form completes to save a card
#   intent(id)                 -> Intent
#   consent(id)                -> Consent: a saved card and the permission to charge it later
#   disable_consent(id)
module Payments
  CURRENCY = "SGD".freeze

  # Airwallex couldn't be reached, or refused the request.
  class Unavailable < StandardError; end

  CardSetup = Data.define(:intent_id, :client_secret)
  Intent = Data.define(:id, :status, :customer_id, :consent_id, :amount_cents)
  Consent = Data.define(:id, :status, :customer_id, :next_triggered_by, :payment_method_id, :brand, :last4,
                        :expiry_month, :expiry_year)

  def self.gateway
    return @gateway if defined?(@gateway)

    @gateway = build
  end

  class << self
    attr_writer :gateway
  end

  def self.on? = !gateway.nil?

  def self.build
    client_id = ENV["AIRWALLEX_CLIENT_ID"].presence
    api_key = ENV["AIRWALLEX_API_KEY"].presence
    return nil unless client_id && api_key

    Airwallex.new(client_id: client_id, api_key: api_key, live: ENV["AIRWALLEX_LIVE"] == "1")
  end
end
