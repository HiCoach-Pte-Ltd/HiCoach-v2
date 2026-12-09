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
#   create_payment(customer_id:, amount_cents:, order_id:) -> Airwallex's id for a payment not yet held
#   start_payment(customer_id:, amount_cents:, order_id:) -> CardSetup: a payment for the student to
#                                 complete in Airwallex's form, where their bank can approve it
#   confirm_hold(intent_id, customer_id:, consent_id:, payment_method_id:)
#                              -> Hold: the amount set aside on the saved card, the student absent
#   release(intent_id)         -> lets a hold go; nothing is taken
#   capture(intent_id, amount_cents) -> takes the money from a hold: all of it or less
#   dispute(id)                -> Dispute: a student's dispute of a charge with their bank
#   create_recipient(swift_code:, account_number:, account_name:)
#                              -> Airwallex's id for a coach's bank account, saved there to pay out to.
#                                 Raises BankAccountRefused when Airwallex won't take the details.
#   delete_recipient(id)       -> removes a saved bank account from Airwallex
module Payments
  CURRENCY = "SGD".freeze
  # What a student sees on their card statement (spec, "Chargebacks").
  DESCRIPTOR = "HICOACH".freeze

  # Airwallex couldn't be reached, or refused the request. code is Airwallex's word for why, when
  # it gave one.
  class Unavailable < StandardError
    attr_reader :code, :status

    # status: the HTTP status of Airwallex's answer, when there was one.
    def initialize(message = nil, code: nil, status: nil)
      super(message)
      @code = code
      @status = status
    end
  end

  # Airwallex won't save a bank account as given: the details aren't a real account's.
  class BankAccountRefused < StandardError; end

  CardSetup = Data.define(:intent_id, :client_secret)
  # status: "held", "needs_action" (the bank wants the student to approve it) or "declined", with
  # Airwallex's failure_code.
  Hold = Data.define(:status, :failure_code)
  Intent = Data.define(:id, :status, :customer_id, :consent_id, :amount_cents)
  Consent = Data.define(:id, :status, :customer_id, :next_triggered_by, :payment_method_id, :brand, :last4,
                        :expiry_month, :expiry_year)
  # stage and status are Airwallex's words (CardDispute); reason is its type of reason, such as
  # "FRAUDULENT"; respond_by is when it needs HiCoach's answer.
  Dispute = Data.define(:id, :intent_id, :stage, :status, :amount_cents, :currency, :reason, :respond_by)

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
