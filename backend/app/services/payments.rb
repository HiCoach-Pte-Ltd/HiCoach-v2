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
#   consents(customer_id)      -> every Consent of a customer
#   disable_consent(id)
#   create_payment(customer_id:, amount_cents:, order_id:) -> Airwallex's id for a payment not yet held
#   start_payment(customer_id:, amount_cents:, order_id:) -> CardSetup: a payment for the student to
#                                 complete in Airwallex's form, where their bank can approve it
#   confirm_hold(intent_id, customer_id:, consent_id:)
#                              -> Hold: the amount set aside on the saved card, the student absent
#   release(intent_id)         -> lets a hold go; nothing is taken
#   capture(intent_id, amount_cents) -> takes the money from a hold: all of it or less. The cents taken when it was taken already, or nil
#   create_refund(intent_id, amount_cents:, request_id:)
#                              -> Refund: money sent back to the card a payment was taken from.
#                                 request_id is HiCoach's own id for it. Raises RefundRefused when
#                                 Airwallex won't make it, and Unavailable when that request_id was used
#                                 before (REQUEST_USED).
#   refund(id)                 -> Refund, as it stands now
#   find_refund(intent_id, request_id) -> Refund or nil: the one made for a request whose answer was lost
#   refunds_of(intent_id)      -> RefundMade for each refund of a payment that Airwallex lists
#   dispute(id)                -> Dispute: a student's dispute of a charge with their bank
#   disputes_changed_since(time) -> the ids of the disputes that Airwallex says changed since then
#   create_recipient(swift_code:, account_number:, account_name:)
#                              -> Airwallex's id for a coach's bank account, saved there to pay out to.
#                                 Raises BankAccountRefused when Airwallex won't take the details.
#   delete_recipient(id)       -> removes a saved bank account from Airwallex
#   send_payout(recipient_id:, amount_cents:, request_id:, reference:)
#                              -> Transfer: money sent from HiCoach's Airwallex balance to a saved bank
#                                 account. request_id is HiCoach's own id for it: Airwallex makes one
#                                 transfer for one request_id. Raises PayoutRefused when it won't make it,
#                                 and Unavailable when that request_id was used before (REQUEST_USED).
#   payout(id)                 -> Transfer, as it stands now
#   find_payout(request_id)    -> Transfer or nil: the transfer made for a request whose answer was lost
#   transactions(from:)        -> [Transaction]: what Airwallex's own list says moved in HiCoach's account since then
#   payments_made(from:)       -> [PaymentMade]: every payment made at Airwallex since then, whatever became of it
#   payouts_made(from:)        -> [PayoutMade]: every transfer made there since then
#   attempt_id(intent_id)      -> Airwallex's id for the last try of a payment, or nil
#   balance_cents              -> what HiCoach's Airwallex account has available, in Singapore dollars
#
# Only cards issued in Singapore are taken (decided 9 Dec 2026; card_allowed?). Airwallex's test
# cards are all issued elsewhere, so the test site names the countries its test cards may also come
# from in AIRWALLEX_TEST_CARD_COUNTRIES ("US"); with the live keys that setting is ignored.
module Payments
  CURRENCY = "SGD".freeze
  DOMESTIC = "SG".freeze
  # What a student sees on their card statement (spec, "Chargebacks"). Airwallex uses it only on an
  # account where it has turned on a name per payment ("dynamic descriptor", by request to their
  # support); otherwise it shows the account's registered business name, as the sandbox does.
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

  # Airwallex gave no answer about the card at all: no connection, its own fault (5xx), too many requests, an
  # unreadable answer, or HiCoach's key refused. So nothing is wrong with the card, which a plain Unavailable (a
  # saved card's permission that no longer works, say) can't promise.
  class OutOfReach < Unavailable; end

  # Airwallex was asked to hold money on the saved card, and refused that with an error in place of a bank's no
  # (PlaceHold). Never one about the payment itself or HiCoach's own access, which another card wouldn't help.
  class CardRefused < Unavailable; end

  # Airwallex's words for "that request_id was used before", for a transfer and for a refund (its Transfers and Refunds
  # pages, 23 Dec 2026; not heard from it yet). It means that an earlier try got there, never that nothing was made.
  REQUEST_USED = %w[request_id_duplicate duplicate_request].freeze

  # How long Airwallex gets to show a transfer or a refund whose answer was lost, before staff can send the money
  # another way (Claude's choice, 24 Dec 2026: how late its lists can be isn't known).
  SHOWS_WITHIN = 30.minutes

  # An Airwallex that says a request_id was used, and still shows nothing for it after this, has nothing to wait for:
  # staff are to look there.
  NOTHING_SHOWN_AFTER = 1.day
  NOTHING_SHOWN = "Airwallex says it had this before, but shows nothing for it. Look in Airwallex before you do anything else: " \
                  "the money may have gone.".freeze

  # Whether that is so for one asked for since then. It is reported once, as it is then recorded as failed.
  def self.nothing_shown?(error, since:)
    return false unless REQUEST_USED.include?(error.code) && since < NOTHING_SHOWN_AFTER.ago

    Rails.error.report(error, handled: true, context: { airwallex_shows_nothing_for_what_was_asked: since.iso8601 })
    true
  end

  # HiCoach won't ask Airwallex: the payer's account is switched off, and no card of a switched-off
  # account is held or charged (Joshua, 12 Dec 2026; Identity::Access.check_payer!). It is an
  # Unavailable, so everything that leaves a hold or a charge for its next run when Airwallex can't be
  # reached leaves this one too: nothing is taken, and nothing is cancelled as a failed hold.
  class AccountOff < Unavailable
    def initialize(message = "the payer's account is switched off") = super
  end

  # Airwallex won't save a bank account as given: the details aren't a real account's.
  class BankAccountRefused < StandardError; end
  # Airwallex won't make a transfer as asked.
  class PayoutRefused < StandardError; end
  # Airwallex won't send money back to a card as asked.
  class RefundRefused < StandardError; end

  # A transfer out of HiCoach's Airwallex account. state is Airwallex's word for where it stands;
  # status is what that means here: "sending", "paid" or "failed".
  Transfer = Data.define(:id, :status, :state, :failure_reason) do
    def self.of(id:, state:, failure_reason: nil)
      status = { "PAID" => "paid", "FAILED" => "failed", "CANCELLED" => "failed" }.fetch(state.to_s, "sending")
      new(id: id, status: status, state: state.to_s, failure_reason: failure_reason)
    end
  end

  # Money going back to a card. state is Airwallex's word for where it stands; status is what that
  # means here: "sent", "done" (from ACCEPTED on, Airwallex counts it as completed) or "failed".
  Refund = Data.define(:id, :status, :state, :failure_reason) do
    def self.of(id:, state:, failure_reason: nil)
      status = { "ACCEPTED" => "done", "SETTLED" => "done", "FAILED" => "failed" }.fetch(state.to_s, "sent")
      new(id: id, status: status, state: state.to_s, failure_reason: failure_reason)
    end
  end

  # A payment and a transfer as Airwallex lists them, for LostHours. taken_cents: what was taken of a payment.
  PaymentMade = Data.define(:id, :status, :order_id, :customer_id, :amount_cents, :taken_cents, :at)
  PayoutMade = Data.define(:id, :status, :request_id, :recipient_id, :amount_cents, :reference, :at)

  # One of a payment's refunds: how much, when, and the request_id of whoever asked for it.
  RefundMade = Data.define(:refund, :request_id, :amount_cents, :made_at)

  # A line of Airwallex's list of what moved. type is its word for what happened ("PAYMENT", "REFUND", "PAYOUT_FAILURE");
  # source_id is the id of what it is about. fee_cents is what Airwallex kept, when it says.
  Transaction = Data.define(:source_id, :type, :amount_cents, :fee_cents, :currency, :at)

  CardSetup = Data.define(:intent_id, :client_secret)
  # status: "held", "needs_action" (the bank wants the student to approve it) or "declined", with
  # Airwallex's failure_code.
  Hold = Data.define(:status, :failure_code)
  # issuer_country: where the card the payment was last tried on was issued ("SG"), when Airwallex says.
  # captured_cents: what was taken of amount_cents, once it was taken and when Airwallex says.
  Intent = Data.define(:id, :status, :customer_id, :consent_id, :amount_cents, :issuer_country, :captured_cents) do
    def initialize(captured_cents: nil, **rest) = super
  end
  # wallet: "apple_pay" or "google_pay" for a card saved through one of them, nil for one typed in.
  # first_intent_id: the payment it was first approved with.
  Consent = Data.define(:id, :status, :customer_id, :next_triggered_by, :payment_method_id, :brand, :last4,
                        :expiry_month, :expiry_year, :issuer_country, :wallet, :first_intent_id, :created_at) do
    def initialize(first_intent_id: nil, created_at: nil, **) = super
  end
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

  # The countries a card may be issued in: Singapore, and on the test site its test cards' too.
  def self.card_countries = countries_from(ENV["AIRWALLEX_LIVE"], ENV["AIRWALLEX_TEST_CARD_COUNTRIES"])

  def self.countries_from(live, also_on_test)
    return [ DOMESTIC ] if live == "1"

    [ DOMESTIC ] + also_on_test.to_s.split(",").map { _1.strip.upcase }.grep(/\A[A-Z]{2}\z/)
  end

  # A card whose country Airwallex doesn't give is not taken.
  def self.card_allowed?(country) = card_countries.include?(country.to_s.upcase)

  def self.on? = !gateway.nil?

  # Whether the card forms on the web pages offer Apple Pay. Only once Airwallex has registered the site's
  # address with Apple (docs/deploy/staging.md, "Apple Pay"): before that the button shows and every try fails.
  def self.apple_pay? = on? && ENV["AIRWALLEX_APPLE_PAY"] == "1"

  # The same for Google Pay, once it is switched on in the Airwallex account and the address is added there
  # (docs/deploy/staging.md, "Google Pay").
  def self.google_pay? = on? && ENV["AIRWALLEX_GOOGLE_PAY"] == "1"

  # The same two in the phone app, which needs set-up of its own (docs/deploy/joshua-steps.md, AA): Google's yes to
  # the Android app, and Apple's Merchant ID for the iPhone app (nil until there is one).
  def self.app_google_pay? = on? && ENV["AIRWALLEX_APP_GOOGLE_PAY"] == "1"
  def self.app_apple_merchant_id = (ENV["AIRWALLEX_APPLE_MERCHANT_ID"].presence if on?)

  # Whether a package can be paid for by PayNow (Packages::PayNow). Off until PayNow is active on the Airwallex
  # account and has been tried there (docs/deploy/staging.md, "PayNow"). A payment already open is still
  # finished after it is switched off.
  def self.paynow? = on? && ENV["AIRWALLEX_PAYNOW"] == "1"

  def self.build
    client_id = ENV["AIRWALLEX_CLIENT_ID"].presence
    api_key = ENV["AIRWALLEX_API_KEY"].presence
    return nil unless client_id && api_key

    Airwallex.new(client_id: client_id, api_key: api_key, live: ENV["AIRWALLEX_LIVE"] == "1")
  end
end
