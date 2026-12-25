require "test_helper"

# What HiCoach sends Airwallex and how it reads the answers. No request leaves the test: http is a
# list of prepared answers.
class PaymentsAirwallexTest < ActiveSupport::TestCase
  setup do
    @requests = []
    @replies = []
    @gateway = Payments::Airwallex.new(client_id: "the-client", api_key: "the-key", http: method(:answer))
  end

  def answer(request)
    @requests << request
    @replies.shift || flunk("a request nobody expected: #{request.path}")
  end

  def reply(code, body)
    response = Net::HTTPResponse::CODE_TO_OBJ.fetch(code.to_s).new("1.1", code.to_s, "")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, body.is_a?(String) ? body : body.to_json)
    response
  end

  def signed_in(lasting: 30.minutes) = reply(201, token: "tok-1", expires_at: (Time.current + lasting).iso8601)
  def sent(index) = JSON.parse(@requests.fetch(index).body)

  test "it signs in with the keys, then sends the token; a customer is only HiCoach's id" do
    @replies.push(signed_in, reply(201, id: "cus_1"))
    assert_equal "cus_1", @gateway.create_customer(users(:lisa))

    login, create = @requests
    assert_equal "api.sandbox.airwallex.com", login.uri.host
    assert_equal "/api/v1/authentication/login", login.path
    assert_equal "the-client", login["x-client-id"]
    assert_equal "the-key", login["x-api-key"]
    assert_equal "/api/v1/pa/customers/create", create.path
    assert_equal "Bearer tok-1", create["Authorization"]
    assert_equal %w[merchant_customer_id request_id], sent(1).keys.sort
    assert_equal users(:lisa).id, sent(1)["merchant_customer_id"]
  end

  test "a card set-up is a zero-amount payment in Singapore dollars" do
    @replies.push(signed_in, reply(201, id: "int_1", client_secret: "secret-1"))
    setup = @gateway.card_setup("cus_1")
    assert_equal "int_1", setup.intent_id
    assert_equal "secret-1", setup.client_secret
    assert_equal "/api/v1/pa/payment_intents/create", @requests.last.path
    assert_equal 0, sent(1)["amount"]
    assert_equal "SGD", sent(1)["currency"]
    assert_equal "cus_1", sent(1)["customer_id"]
    assert sent(1)["request_id"].present?
  end

  test "a customer's permissions are read page by page, with the payment each was approved with" do
    one = { id: "cst_1", status: "VERIFIED", customer_id: "cus_1", next_triggered_by: "merchant",
            initial_payment_intent_id: "int_1", created_at: "2026-12-12T01:00:00+0000" }
    @replies.push(signed_in, reply(200, has_more: true, items: [ one ]), reply(200, has_more: false, items: [ one.merge(id: "cst_2", status: "DISABLED") ]))
    first, second = @gateway.consents("cus_1")
    assert_equal [ "/api/v1/pa/payment_consents?customer_id=cus_1&page_num=0&page_size=100",
                   "/api/v1/pa/payment_consents?customer_id=cus_1&page_num=1&page_size=100" ], @requests.last(2).map(&:path)
    assert_equal [ "cst_1", "VERIFIED", "int_1", t("2026-12-12 09:00") ], [ first.id, first.status, first.first_intent_id, first.created_at ]
    assert_equal [ "cst_2", "DISABLED" ], [ second.id, second.status ]
  end

  test "a list of permissions that can't be read, or never ends, is no answer" do
    @replies.push(signed_in, reply(200, {}))
    assert_raises(Payments::Unavailable) { @gateway.consents("cus_1") }
    @replies.push(*Array.new(20) { reply(200, has_more: true, items: []) })
    assert_raises(Payments::Unavailable) { @gateway.consents("cus_1") }
    assert_raises(Payments::Unavailable) { @gateway.consents("") }
  end

  test "the token is kept until shortly before it runs out" do
    @replies.push(signed_in, reply(201, id: "cus_1"), reply(201, id: "cus_2"))
    @gateway.create_customer(users(:lisa))
    travel 20.minutes
    @gateway.create_customer(users(:marcus))
    assert_equal 3, @requests.size

    @replies.push(signed_in, reply(201, id: "cus_3"))
    travel 9.minutes
    @gateway.create_customer(users(:priya))
    assert_equal "/api/v1/authentication/login", @requests[3].path
  end

  test "a payment and a saved card are read from Airwallex's answers" do
    @replies.push(signed_in,
                  reply(200, id: "int_1", status: "SUCCEEDED", customer_id: "cus_1", payment_consent_id: "cst_1", amount: 0),
                  reply(200, id: "int_2", status: "SUCCEEDED", customer_id: "cus_1", amount: 80.5, captured_amount: 40.25,
                             latest_payment_attempt: { payment_consent_id: "cst_2",
                                                       payment_method: { card: { issuer_country_code: "us" } } }),
                  reply(200, id: "cst_1", status: "VERIFIED", customer_id: "cus_1", next_triggered_by: "merchant",
                             payment_method: { id: "mtd_1", type: "card",
                                               card: { brand: "visa", last4: "4242", expiry_month: "12", expiry_year: "2030",
                                                       issuer_country_code: "SG" } }))
    intent = @gateway.intent("int_1")
    assert_equal [ "SUCCEEDED", "cus_1", "cst_1", 0 ], [ intent.status, intent.customer_id, intent.consent_id, intent.amount_cents ]
    assert_equal "/api/v1/pa/payment_intents/int_1", @requests.last.path

    later = @gateway.intent("int_2")
    assert_equal [ "cst_2", 8050 ], [ later.consent_id, later.amount_cents ]
    # What was taken of it, when Airwallex says.
    assert_equal [ nil, 4025 ], [ intent.captured_cents, later.captured_cents ]
    # Where the card was issued, when Airwallex says.
    assert_equal [ nil, "US" ], [ intent.issuer_country, later.issuer_country ]

    consent = @gateway.consent("cst_1")
    assert_equal "/api/v1/pa/payment_consents/cst_1", @requests.last.path
    assert_equal [ "VERIFIED", "cus_1", "merchant", "mtd_1", "visa", "4242", 12, 2030 ],
                 [ consent.status, consent.customer_id, consent.next_triggered_by, consent.payment_method_id, consent.brand,
                   consent.last4, consent.expiry_month, consent.expiry_year ]
    assert_equal [ "SG", nil ], [ consent.issuer_country, consent.wallet ]
  end

  test "a card behind Apple Pay is read as a card is, its country too" do
    card = { brand: "mastercard", last4: "5454", expiry_month: "11", expiry_year: "2029", issuer_country_code: "SG" }
    apple_pay = { id: "mtd_1", type: "applepay", applepay: { payment_data_type: "encrypted_payment_token", tokenized_card: card } }
    @replies.push(signed_in,
                  reply(200, id: "cst_1", status: "VERIFIED", customer_id: "cus_1", next_triggered_by: "merchant", payment_method: apple_pay),
                  reply(200, id: "int_1", status: "REQUIRES_CAPTURE", customer_id: "cus_1", amount: 80,
                             latest_payment_attempt: { payment_method: apple_pay }))
    consent = @gateway.consent("cst_1")
    assert_equal [ "apple_pay", "mastercard", "5454", 11, 2029, "SG" ],
                 [ consent.wallet, consent.brand, consent.last4, consent.expiry_month, consent.expiry_year, consent.issuer_country ]
    assert_equal "SG", @gateway.intent("int_1").issuer_country
  end

  test "a card behind Google Pay is read as a card is, its country too" do
    card = { brand: "visa", last4: "4242", expiry_month: "12", expiry_year: "2030", issuer_country_code: "MY" }
    google_pay = { id: "mtd_1", type: "googlepay", googlepay: { payment_data_type: "encrypted_payment_token", tokenized_card: card } }
    @replies.push(signed_in,
                  reply(200, id: "cst_1", status: "VERIFIED", customer_id: "cus_1", next_triggered_by: "merchant", payment_method: google_pay),
                  reply(200, id: "int_1", status: "REQUIRES_CAPTURE", customer_id: "cus_1", amount: 80,
                             latest_payment_attempt: { payment_method: google_pay }))
    consent = @gateway.consent("cst_1")
    assert_equal [ "google_pay", "visa", "4242", 12, 2030, "MY" ],
                 [ consent.wallet, consent.brand, consent.last4, consent.expiry_month, consent.expiry_year, consent.issuer_country ]
    assert_equal "MY", @gateway.intent("int_1").issuer_country
  end

  test "ending a card's permission" do
    @replies.push(signed_in, reply(200, id: "cst_1", status: "DISABLED"))
    assert_nil @gateway.disable_consent("cst_1")
    assert_equal "/api/v1/pa/payment_consents/cst_1/disable", @requests.last.path
    assert sent(1)["request_id"].present?
  end

  test "a card's permission that has ended already counts as ended; one that hasn't is still an error" do
    refused = -> { reply(400, code: "invalid_status_for_operation", message: "no") }
    @replies.push(signed_in, refused.call, reply(200, id: "cst_1", status: "DISABLED"))
    assert_nil @gateway.disable_consent("cst_1")

    @replies.push(refused.call, reply(200, id: "cst_1", status: "VERIFIED"))
    assert_raises(Payments::Unavailable) { @gateway.disable_consent("cst_1") }
  end

  test "a refused card payment says Airwallex's code and its sentence; a refused payout never its sentence" do
    @replies.push(signed_in, reply(400, code: "validation_error", message: "card must be provided
 when type is card"))
    error = assert_raises(Payments::Unavailable) { @gateway.card_setup("cus_1") }
    assert_equal "Airwallex answered 400 validation_error: card must be provided when type is card", error.message

    @replies.push(reply(500, code: "internal_error", message: "account 123-456-789 has a private detail"))
    error = assert_raises(Payments::Unavailable) { @gateway.payout("tra_1") }
    assert_equal "Airwallex answered 500 internal_error", error.message
  end

  test "a refusal names the request field Airwallex faults, when it is a field's name" do
    @replies.push(signed_in, reply(400, code: "validation_error", source: "payment_method.id", message: "must be provided"))
    error = assert_raises(Payments::Unavailable) { @gateway.card_setup("cus_1") }
    assert_equal "Airwallex answered 400 validation_error (payment_method.id): must be provided", error.message

    @replies.push(reply(400, code: "validation_error", source: "a private detail"))
    error = assert_raises(Payments::Unavailable) { @gateway.card_setup("cus_1") }
    assert_equal "Airwallex answered 400 validation_error", error.message
  end

  test "wrong keys, too many requests, Airwallex's own fault and an unreadable answer: Airwallex is out of reach, so it isn't the card" do
    @replies.push(reply(401, code: "credentials_invalid"))
    assert_raises(Payments::OutOfReach) { @gateway.create_customer(users(:lisa)) }

    @replies.push(signed_in, reply(200, "<html>not json</html>"), reply(429, code: "too_many_requests"), reply(500, code: "internal_error"))
    3.times { assert_raises(Payments::OutOfReach) { @gateway.intent("int_1") } }

    @replies.push(reply(400, code: "validation_error"))
    refused = assert_raises(Payments::Unavailable) { @gateway.confirm_hold("int_9", customer_id: "cus_1", consent_id: "cst_1") }
    assert_not_kind_of Payments::OutOfReach, refused, "Airwallex answered, so the card's permission may be what is wrong"
  end

  test "an id that could change the address is never sent" do
    assert_raises(Payments::Unavailable) { @gateway.intent("int_1/../../customers") }
    assert_raises(Payments::Unavailable) { @gateway.consent("") }
    assert_empty @requests
  end

  test "the real Airwallex is only used when asked for" do
    assert_equal "sandbox", @gateway.env
    live = Payments::Airwallex.new(client_id: "c", api_key: "k", live: true, http: method(:answer))
    @replies.push(signed_in, reply(201, id: "cus_1"))
    live.create_customer(users(:lisa))
    assert_equal "api.airwallex.com", @requests.first.uri.host
    assert_equal "prod", live.env
  end

  test "a lesson's payment is made in dollars and cents, with HICOACH for the card statement" do
    @replies.push(signed_in, reply(201, id: "int_9"))
    assert_equal "int_9", @gateway.create_payment(customer_id: "cus_1", amount_cents: 7628, order_id: "lesson-abc")
    assert_equal "/api/v1/pa/payment_intents/create", @requests.last.path
    assert_equal [ 76.28, "SGD", "cus_1", "lesson-abc", "HICOACH" ],
                 sent(1).values_at("amount", "currency", "customer_id", "merchant_order_id", "descriptor")
  end

  test "a hold asks the saved card to set the money aside, with the student absent" do
    @replies.push(signed_in, reply(200, id: "int_9", status: "REQUIRES_CAPTURE"))
    hold = @gateway.confirm_hold("int_9", customer_id: "cus_1", consent_id: "cst_1")
    assert_equal [ "held", nil ], [ hold.status, hold.failure_code ]
    assert_equal "/api/v1/pa/payment_intents/int_9/confirm", @requests.last.path
    assert_equal %w[customer_id payment_consent_id payment_method_options request_id], sent(1).keys.sort
    assert_equal [ "cus_1", "cst_1" ], sent(1).values_at("customer_id", "payment_consent_id")
    assert_equal false, sent(1).dig("payment_method_options", "card", "auto_capture")
  end

  test "a bank that wants the student's approval is needs_action" do
    @replies.push(signed_in, reply(200, id: "int_9", status: "REQUIRES_CUSTOMER_ACTION"))
    hold = @gateway.confirm_hold("int_9", customer_id: "cus_1", consent_id: "cst_1")
    assert_equal "needs_action", hold.status
  end

  test "the bank saying no is a declined hold with its reason" do
    @replies.push(signed_in, reply(400, code: "issuer_declined", message: "private detail"))
    hold = @gateway.confirm_hold("int_9", customer_id: "cus_1", consent_id: "cst_1")
    assert_equal [ "declined", "issuer_declined" ], [ hold.status, hold.failure_code ]
  end

  test "any other refusal of a hold, or a status nobody expected, is not a decline" do
    @replies.push(signed_in, reply(400, code: "validation_error"))
    error = assert_raises(Payments::Unavailable) do
      @gateway.confirm_hold("int_9", customer_id: "cus_1", consent_id: "cst_1")
    end
    assert_equal "validation_error", error.code

    @replies.push(reply(200, id: "int_9", status: "REQUIRES_PAYMENT_METHOD"))
    assert_raises(Payments::Unavailable) do
      @gateway.confirm_hold("int_9", customer_id: "cus_1", consent_id: "cst_1")
    end

    @replies.push(reply(503, "down"))
    assert_raises(Payments::Unavailable) do
      @gateway.confirm_hold("int_9", customer_id: "cus_1", consent_id: "cst_1")
    end
  end

  test "the charge takes the amount from the hold; one already taken counts as taken" do
    @replies.push(signed_in, reply(200, id: "int_9", status: "SUCCEEDED"))
    assert_nil @gateway.capture("int_9", 7628)
    assert_equal "/api/v1/pa/payment_intents/int_9/capture", @requests.last.path
    assert_equal 76.28, sent(1)["amount"]
    assert sent(1)["request_id"].present?

    @replies.push(reply(400, code: "invalid_status_for_operation"), reply(200, id: "int_9", status: "SUCCEEDED"))
    assert_nil @gateway.capture("int_9", 7628), "it doesn't say how much was taken"

    @replies.push(reply(400, code: "invalid_status_for_operation"), reply(200, id: "int_9", status: "SUCCEEDED", amount: 160, captured_amount: 80.5))
    assert_equal 8050, @gateway.capture("int_9", 7628), "what was taken, not what was held"

    @replies.push(reply(400, code: "invalid_status_for_operation"), reply(200, id: "int_9", status: "CANCELLED"))
    assert_raises(Payments::Unavailable) { @gateway.capture("int_9", 7628) }
  end

  test "releasing a hold cancels the payment; one already cancelled counts as released" do
    @replies.push(signed_in, reply(200, id: "int_9", status: "CANCELLED"))
    assert_nil @gateway.release("int_9")
    assert_equal "/api/v1/pa/payment_intents/int_9/cancel", @requests.last.path

    @replies.push(reply(400, code: "invalid_status_for_operation"), reply(200, id: "int_9", status: "CANCELLED"))
    assert_nil @gateway.release("int_9")

    @replies.push(reply(400, code: "invalid_status_for_operation"), reply(200, id: "int_9", status: "SUCCEEDED"))
    assert_raises(Payments::Unavailable) { @gateway.release("int_9") }
  end

  test "the disputes that changed are read from Airwallex's list, by the time in UTC" do
    @replies.push(signed_in, reply(200, items: [ { id: "dst_1", status: "WON" }, { id: "dst_2" } ]), reply(200, items: []))
    assert_equal %w[dst_1 dst_2], @gateway.disputes_changed_since(t("2026-12-09 08:45"))
    assert_equal "/api/v1/pa/payment_disputes?from_updated_at=2026-12-09T00:45:00Z&size=1000", @requests.last.path
    assert_empty @gateway.disputes_changed_since(t("2026-12-09 08:45"))
  end

  test "half a list of disputes isn't read as if the rest weren't there" do
    full = Array.new(1000) { { id: "dst_#{_1}" } }
    @replies.push(signed_in, reply(200, {}), reply(200, items: nil), reply(200, items: full), reply(200, items: full.drop(1)))
    3.times { assert_raises(Payments::Unavailable) { @gateway.disputes_changed_since(t("2026-12-09 08:45")) } }
    assert_equal 999, @gateway.disputes_changed_since(t("2026-12-09 08:45")).size
  end

  test "a dispute without an id in the list is nil, beside the others" do
    @replies.push(signed_in, reply(200, items: [ { id: "dst_1" }, {}, { id: "" }, nil, { id: "dst_2" } ]))
    assert_equal [ "dst_1", nil, nil, nil, "dst_2" ], @gateway.disputes_changed_since(t("2026-12-09 08:45"))
  end

  test "a dispute is read with its payment, stage, amount and the date to answer by" do
    @replies.push(signed_in, reply(200, id: "dst_1", payment_intent_id: "int_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                                        amount: 80.5, currency: "SGD", due_at: "2026-12-20T02:00:00+00:00", created_at: "2026-12-10T01:30:05+00:00",
                                        reason: { original_code: "4837", description: "Fraudulent transaction.", type: "FRAUDULENT" }))
    dispute = @gateway.dispute("dst_1")
    assert_equal "/api/v1/pa/payment_disputes/dst_1", @requests.last.path
    assert_equal [ "dst_1", "int_1", "CHARGEBACK", "REQUIRES_RESPONSE", 8050, "SGD", "FRAUDULENT", Time.utc(2026, 12, 20, 2), Time.utc(2026, 12, 10, 1, 30, 5) ],
                 [ dispute.id, dispute.intent_id, dispute.stage, dispute.status, dispute.amount_cents, dispute.currency,
                   dispute.reason, dispute.respond_by, dispute.made_at ]

    # With no reason or date given.
    @replies.push(reply(200, id: "dst_2", payment_intent_id: "int_2", stage: "RFI", status: "REQUIRES_RESPONSE", amount: 10, currency: "SGD"))
    bare = @gateway.dispute("dst_2")
    assert_equal [ nil, nil, nil ], [ bare.reason, bare.respond_by, bare.made_at ]
    assert_raises(Payments::Unavailable) { @gateway.dispute("../accounts") }
  end

  test "a coach's bank account is saved as a person's Singapore account, paid by instant transfer" do
    @replies.push(signed_in, reply(201, id: "ben-1"))
    assert_equal "ben-1", @gateway.create_recipient(swift_code: "DBSSSGSG", account_number: "123456789", account_name: "Tan Wei Ming")
    assert_equal "/api/v1/beneficiaries/create", @requests.last.path
    assert_equal "2025-06-30", @requests.last["x-api-version"]
    assert_equal [ "LOCAL" ], sent(1)["transfer_methods"]
    beneficiary = sent(1)["beneficiary"]
    assert_equal [ "BANK_ACCOUNT", "PERSONAL", "Tan Wei", "Ming" ], beneficiary.values_at("type", "entity_type", "first_name", "last_name")
    assert_equal({ "account_currency" => "SGD", "account_name" => "Tan Wei Ming", "account_number" => "123456789",
                   "swift_code" => "DBSSSGSG", "bank_country_code" => "SG", "local_clearing_system" => "FAST" },
                 beneficiary["bank_details"])

    # A name of one word is sent as both names.
    @replies.push(reply(201, id: "ben-2"))
    @gateway.create_recipient(swift_code: "DBSSSGSG", account_number: "123456789", account_name: "Sukarno")
    assert_equal [ "Sukarno", "Sukarno" ], sent(2)["beneficiary"].values_at("first_name", "last_name")
  end

  test "details Airwallex won't take are a refusal; any other fault is not" do
    @replies.push(signed_in, reply(400, code: "invalid_argument", message: "account_number is not valid"))
    error = assert_raises(Payments::BankAccountRefused) do
      @gateway.create_recipient(swift_code: "DBSSSGSG", account_number: "123456789", account_name: "Tan Wei Ming")
    end
    assert_equal "Airwallex answered 400 invalid_argument", error.message

    @replies.push(reply(500, code: "service_unavailable"))
    error = assert_raises(Payments::Unavailable) do
      @gateway.create_recipient(swift_code: "DBSSSGSG", account_number: "123456789", account_name: "Tan Wei Ming")
    end
    assert_equal [ "service_unavailable", 500 ], [ error.code, error.status ]
  end

  test "a replaced bank account is removed from Airwallex" do
    @replies.push(signed_in, reply(200, "true"))
    assert_nil @gateway.delete_recipient("370d83d6-52e8-4bdd-97b6-56d18c5ba4d0")
    assert_equal "/api/v1/beneficiaries/370d83d6-52e8-4bdd-97b6-56d18c5ba4d0/delete", @requests.last.path
    assert_equal "2025-06-30", @requests.last["x-api-version"]
    assert_raises(Payments::Unavailable) { @gateway.delete_recipient("../transfers") }
  end

  test "a refund goes back to the payment it came from, made once for its request" do
    @replies.push(signed_in, reply(201, id: "rfd_1", status: "RECEIVED", request_id: "req-1"))
    refund = @gateway.create_refund("int_1", amount_cents: 3999, request_id: "req-1")
    assert_equal [ "rfd_1", "sent", "RECEIVED", nil ], [ refund.id, refund.status, refund.state, refund.failure_reason ]
    assert_equal "/api/v1/pa/refunds/create", @requests.last.path
    assert_equal({ "request_id" => "req-1", "payment_intent_id" => "int_1", "amount" => 39.99 }, sent(1))

    @replies.push(reply(400, code: "amount_above_limit"), reply(500, code: "internal_error"))
    assert_raises(Payments::RefundRefused) { @gateway.create_refund("int_1", amount_cents: 100, request_id: "req-2") }
    assert_raises(Payments::Unavailable) { @gateway.create_refund("int_1", amount_cents: 100, request_id: "req-2") }
    # A number used before means an earlier try got there: never that the refund is refused.
    @replies.push(reply(400, code: "duplicate_request"))
    assert_raises(Payments::Unavailable) { @gateway.create_refund("int_1", amount_cents: 100, request_id: "req-2") }
  end

  test "a refund is read as sent, done or failed, and found by its request" do
    @replies.push(signed_in, reply(200, id: "rfd_1", status: "ACCEPTED"), reply(200, id: "rfd_1", status: "SETTLED"),
                  reply(200, id: "rfd_1", status: "FAILED", failure_details: { code: "provider_declined", message: "Too old" }),
                  reply(200, items: [ { id: "rfd_9", status: "RECEIVED", request_id: "req-9" } ]), reply(200, items: []))
    assert_equal %w[done done], Array.new(2) { @gateway.refund("rfd_1").status }
    assert_equal [ "failed", "provider_declined: Too old" ], @gateway.refund("rfd_1").then { [ _1.status, _1.failure_reason ] }
    assert_equal "rfd_9", @gateway.find_refund("int_1", "req-9").id
    assert_equal "/api/v1/pa/refunds?payment_intent_id=int_1&page_size=100", @requests.last.path
    assert_nil @gateway.find_refund("int_1", "req-10")
    assert_raises(Payments::Unavailable) { @gateway.refund("../accounts") }
  end

  test "a payment's refunds are read with how much, when and whose request each was" do
    @replies.push(signed_in, reply(200, items: [ { id: "rfd_1", status: "SETTLED", request_id: "web-1", amount: 39.99, created_at: "2026-12-17T04:00:00+0000" },
                                                 { id: "rfd_2", status: "RECEIVED", request_id: "req-2", amount: 40 } ]))
    first, second = @gateway.refunds_of("int_1")
    assert_equal [ "rfd_1", "done", "web-1", 3999, t("2026-12-17 12:00") ], [ first.refund.id, first.refund.status, first.request_id, first.amount_cents, first.made_at ]
    assert_equal [ "sent", 4000, nil ], [ second.refund.status, second.amount_cents, second.made_at ]
  end

  test "a payout is a local transfer in Singapore dollars to a saved bank account, made once for its request" do
    @replies.push(signed_in, reply(201, id: "tfr-1", status: "SCHEDULED", request_id: "req-1"))
    transfer = @gateway.send_payout(recipient_id: "ben-1", amount_cents: 140_972, request_id: "req-1", reference: "HiCoach payout")
    assert_equal [ "tfr-1", "sending", "SCHEDULED", nil ], [ transfer.id, transfer.status, transfer.state, transfer.failure_reason ]
    assert_equal "/api/v1/transfers/create", @requests.last.path
    assert_equal "2025-06-30", @requests.last["x-api-version"]
    assert_equal({ "beneficiary_id" => "ben-1", "request_id" => "req-1", "reference" => "HiCoach payout",
                   "transfer_amount" => "1409.72", "transfer_currency" => "SGD", "source_currency" => "SGD",
                   "transfer_method" => "LOCAL", "reason" => "professional_business_services" }, sent(1))

    @replies.push(reply(400, code: "invalid_argument"))
    assert_raises(Payments::PayoutRefused) do
      @gateway.send_payout(recipient_id: "ben-1", amount_cents: 100, request_id: "req-2", reference: "HiCoach payout")
    end
    # A number used before means an earlier try got there: never that the payout is refused.
    %w[request_id_duplicate duplicate_request].each do |code|
      @replies.push(reply(400, code: code))
      assert_raises(Payments::Unavailable, code) do
        @gateway.send_payout(recipient_id: "ben-1", amount_cents: 100, request_id: "req-1", reference: "HiCoach payout")
      end
    end
    @replies.push(reply(409, code: "conflict"))
    assert_raises(Payments::Unavailable) do
      @gateway.send_payout(recipient_id: "ben-1", amount_cents: 100, request_id: "req-2", reference: "HiCoach payout")
    end
  end

  test "a payout is read as sending, paid or failed, with Airwallex's reason" do
    @replies.push(signed_in, reply(200, id: "tfr-1", status: "PAID"),
                  reply(200, id: "tfr-1", status: "FAILED", failure_reason: "90101: Invalid account name/number"),
                  reply(200, id: "tfr-1", status: "CANCELLED"), reply(200, id: "tfr-1", status: "SENT"))
    assert_equal %w[paid PAID], @gateway.payout("tfr-1").then { [ _1.status, _1.state ] }
    assert_equal "/api/v1/transfers/tfr-1", @requests.last.path
    assert_equal [ "failed", "90101: Invalid account name/number" ], @gateway.payout("tfr-1").then { [ _1.status, _1.failure_reason ] }
    assert_equal "failed", @gateway.payout("tfr-1").status
    assert_equal "sending", @gateway.payout("tfr-1").status
    assert_raises(Payments::Unavailable) { @gateway.payout("../balances") }
  end

  test "a payout whose answer was lost is found by its request" do
    @replies.push(signed_in, reply(200, items: [ { id: "tfr-9", status: "PROCESSING", request_id: "req-9" } ]), reply(200, items: []))
    assert_equal [ "tfr-9", "sending" ], @gateway.find_payout("req-9").then { [ _1.id, _1.status ] }
    assert_equal "/api/v1/transfers?request_id=req-9", @requests.last.path
    assert_nil @gateway.find_payout("req-10")
  end

  test "the balance is what is available in Singapore dollars" do
    @replies.push(signed_in, reply(200, [ { currency: "USD", available_amount: 50, account_type: "cash" },
                                          { currency: "SGD", available_amount: 1234.56, pending_amount: 10, account_type: "cash" } ]),
                  reply(200, []))
    assert_equal 123_456, @gateway.balance_cents
    assert_equal "/api/v1/balances/current", @requests.last.path
    assert_equal 0, @gateway.balance_cents
  end

  test "Airwallex's list of what moved is read page by page, in cents, with a time without a zone as UTC" do
    item = { source_id: "int_1", source_type: "PAYMENT_ATTEMPT", transaction_type: "PAYMENT", amount: 80.1, fee: 3.14, currency: "SGD",
             status: "PENDING", created_at: "2026-12-15T03:02:00" }
    @replies.push(signed_in, reply(200, has_more: true, items: [ item, item.merge(status: "CANCELLED") ]),
                  reply(200, has_more: false, items: [ item.merge(source_id: "rfd_1", transaction_type: "REFUND", amount: -30, fee: nil, created_at: "2026-12-15T11:02:00+0800") ]))
    first, second = @gateway.transactions(from: t("2026-12-14 00:00"))
    assert_equal [ "int_1", "PAYMENT", 8010, 314, "SGD", t("2026-12-15 11:02") ], first.deconstruct
    assert_equal [ "rfd_1", "REFUND", -3000, nil, t("2026-12-15 11:02") ], second.deconstruct.values_at(0, 1, 2, 3, 5)
    assert_equal "/api/v1/financial_transactions?from_created_at=2026-12-13T16:00:00Z&page_num=1&page_size=1000", @requests.last.path

    @replies.push(reply(200, []))
    assert_raises(Payments::Unavailable) { @gateway.transactions(from: t("2026-12-14 00:00")) }
  end

  test "every payment and transfer made since a time is listed, page after page, or it says that it can't" do
    made = ->(id, **more) { { id: id, status: "SUCCEEDED", merchant_order_id: "lesson-1", customer_id: "cus_1", amount: 80, captured_amount: 60.5, created_at: "2026-12-15T03:02:00+0000" }.merge(more) }
    @replies.push(signed_in, reply(200, has_more: true, items: [ made.("int_1") ]), reply(200, has_more: false, items: [ made.("int_2", captured_amount: nil) ]))
    first, second = @gateway.payments_made(from: t("2026-12-14 00:00"))
    assert_equal [ "int_1", "SUCCEEDED", "lesson-1", "cus_1", 8000, 6050, t("2026-12-15 11:02") ], first.deconstruct
    # Without the amount taken, all of it counts: never "nothing was taken".
    assert_equal 8000, second.taken_cents
    assert_equal "/api/v1/pa/payment_intents?from_created_at=2026-12-13T16:00:00Z&page_size=100&page_num=1", @requests.last.path

    # One that moved to the next page while the list was read comes once, as it was last.
    @replies.push(reply(200, has_more: true, items: [ made.("int_1", status: "REQUIRES_CAPTURE") ]), reply(200, has_more: false, items: [ made.("int_1") ]))
    assert_equal [ [ "int_1", "SUCCEEDED" ] ], @gateway.payments_made(from: t("2026-12-14 00:00")).map { [ _1.id, _1.status ] }

    sent = { id: "tfr_1", status: "PAID", request_id: "req-1", beneficiary_id: "ben_1", reference: "HiCoach payout", transfer_amount: 76.12, created_at: "2026-12-15T03:02:00+0000" }
    # Its last page can still carry a bookmark: an empty page after it is the end.
    @replies.push(reply(200, page_after: "a b", items: [ sent ]), reply(200, page_after: "c", items: []))
    assert_equal [ [ "tfr_1", "PAID", "req-1", "ben_1", 7612, "HiCoach payout", t("2026-12-15 11:02") ] ], @gateway.payouts_made(from: t("2026-12-14 00:00")).map(&:deconstruct)
    assert_equal "/api/v1/transfers?from_created_at=2026-12-13T16:00:00Z&page_size=1000&page=a+b", @requests.last.path

    back = { id: "rfd_1", status: "ACCEPTED", request_id: "req-2", payment_intent_id: "int_9", amount: 30, created_at: "2026-12-15T03:02:00+0000" }
    @replies.push(reply(200, has_more: true, items: [ back ]), reply(200, has_more: false, items: [ back.merge(id: "rfd_2", request_id: nil) ]))
    first, second = @gateway.refunds_made(from: t("2026-12-14 00:00"))
    assert_equal [ "rfd_1", "done", "req-2", 3000, t("2026-12-15 11:02"), "int_9" ], [ first.refund.id, first.refund.status, first.request_id, first.amount_cents, first.made_at, first.intent_id ]
    assert_equal [ "rfd_2", nil ], [ second.refund.id, second.request_id ]
    assert_equal "/api/v1/pa/refunds?from_created_at=2026-12-13T16:00:00Z&page_size=100&page_num=1", @requests.last.path

    %i[payments_made refunds_made].each do |list|
      @replies.push(reply(200, []))
      assert_raises(Payments::Unavailable) { @gateway.public_send(list, from: t("2026-12-14 00:00")) }
    end
  end

  test "a full page that doesn't say whether more follow is no whole list" do
    items = ->(count) { Array.new(count) { { id: "it_#{_1}", amount: 80, transfer_amount: 80, created_at: "2026-12-15T03:02:00+0000" } } }
    from = t("2026-12-14 00:00")
    @replies.push(signed_in, reply(200, items: items.(100)))
    assert_raises(Payments::Unavailable) { @gateway.payments_made(from: from) }
    @replies.push(reply(200, items: items.(1000)))
    assert_raises(Payments::Unavailable) { @gateway.payouts_made(from: from) }

    @replies.push(reply(200, has_more: false, items: items.(100)), reply(200, page_after: nil, items: items.(1000)), reply(200, items: items.(3)))
    assert_equal [ 100, 1000, 3 ], [ @gateway.payments_made(from: from), @gateway.payouts_made(from: from), @gateway.payouts_made(from: from) ].map(&:size)
  end

  test "the id of a payment's last try is read" do
    @replies.push(signed_in, reply(200, id: "int_1", latest_payment_attempt: { id: "att_1" }), reply(200, id: "int_2"))
    assert_equal [ "att_1", nil ], [ @gateway.attempt_id("int_1"), @gateway.attempt_id("int_2") ]
  end

  test "payments are off without keys" do
    assert_nil Payments.build
  end
end
