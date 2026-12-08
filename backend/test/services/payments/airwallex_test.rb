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
                  reply(200, id: "int_2", status: "SUCCEEDED", customer_id: "cus_1", amount: 80.5,
                             latest_payment_attempt: { payment_consent_id: "cst_2" }),
                  reply(200, id: "cst_1", status: "VERIFIED", customer_id: "cus_1", next_triggered_by: "merchant",
                             payment_method: { id: "mtd_1", type: "card",
                                               card: { brand: "visa", last4: "4242", expiry_month: "12", expiry_year: "2030" } }))
    intent = @gateway.intent("int_1")
    assert_equal [ "SUCCEEDED", "cus_1", "cst_1", 0 ], [ intent.status, intent.customer_id, intent.consent_id, intent.amount_cents ]
    assert_equal "/api/v1/pa/payment_intents/int_1", @requests.last.path

    later = @gateway.intent("int_2")
    assert_equal [ "cst_2", 8050 ], [ later.consent_id, later.amount_cents ]

    consent = @gateway.consent("cst_1")
    assert_equal "/api/v1/pa/payment_consents/cst_1", @requests.last.path
    assert_equal [ "VERIFIED", "cus_1", "merchant", "mtd_1", "visa", "4242", 12, 2030 ],
                 [ consent.status, consent.customer_id, consent.next_triggered_by, consent.payment_method_id, consent.brand,
                   consent.last4, consent.expiry_month, consent.expiry_year ]
  end

  test "ending a card's permission" do
    @replies.push(signed_in, reply(200, id: "cst_1", status: "DISABLED"))
    assert_nil @gateway.disable_consent("cst_1")
    assert_equal "/api/v1/pa/payment_consents/cst_1/disable", @requests.last.path
    assert sent(1)["request_id"].present?
  end

  test "a refusal says Airwallex's code and never its message" do
    @replies.push(signed_in, reply(400, code: "invalid_argument", message: "customer cus_1 has a private detail"))
    error = assert_raises(Payments::Unavailable) { @gateway.card_setup("cus_1") }
    assert_includes error.message, "400 invalid_argument"
    assert_not_includes error.message, "private detail"
  end

  test "wrong keys and an unreadable answer are both unavailable" do
    @replies.push(reply(401, code: "credentials_invalid"))
    assert_raises(Payments::Unavailable) { @gateway.create_customer(users(:lisa)) }

    @replies.push(signed_in, reply(200, "<html>not json</html>"))
    assert_raises(Payments::Unavailable) { @gateway.intent("int_1") }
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

  test "payments are off without keys" do
    assert_nil Payments.build
  end
end
