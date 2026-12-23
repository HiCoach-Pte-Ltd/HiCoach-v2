require "test_helper"
require "rake"

class PaymentsSandboxChecksTest < ActiveSupport::TestCase
  ENV_ON_TEST_SITE = { "HICOACH_STAGING" => "1", "AIRWALLEX_CLIENT_ID" => "the-client", "AIRWALLEX_API_KEY" => "the-key" }.freeze

  # Airwallex's test site, as its documentation describes it. says: another code than the documented one, by what was
  # asked twice. repeats: what it does a second time instead of saying no. amount_first: it looks at the amount before
  # the number a request was given.
  class Site
    attr_reader :requests, :recipients, :payments, :refunds, :transfers
    attr_accessor :says, :repeats, :balance, :asks_first, :amount_first, :rows

    def initialize
      @requests = []
      @says = {}
      @repeats = []
      @balance = 500
      @asks_first = []
      @rows = ->(_site) { [] }
      @payments = {}
      @refunds = []
      @transfers = []
      @recipients = []
    end

    def call(request)
      @requests << request
      code, body = answer(request.method, request.path, request.body.present? ? JSON.parse(request.body) : {})
      Net::HTTPResponse::CODE_TO_OBJ.fetch(code.to_s).new("1.1", code.to_s, "").tap do |response|
        response.instance_variable_set(:@read, true)
        response.instance_variable_set(:@body, body.to_json)
      end
    end

    private

    def answer(verb, path, sent)
      case [ verb, path ]
      in [ "POST", "/api/v1/authentication/login" ] then [ 201, { token: "the-token", expires_at: 30.minutes.from_now.iso8601 } ]
      in [ "POST", "/api/v1/pa/payment_intents/create" ]
        id = "int_#{@payments.size + 1}"
        [ 201, @payments[id] = { id: id, status: "REQUIRES_PAYMENT_METHOD", amount: sent["amount"], captured_amount: 0, latest_payment_attempt: { id: "att_#{@payments.size + 1}" } } ]
      in [ "POST", %r{/payment_intents/(\w+)/confirm} ]
        [ 200, @payments[$1].merge!(status: asks_first.include?(sent["payment_consent_id"]) ? "REQUIRES_CUSTOMER_ACTION" : "REQUIRES_CAPTURE") ]
      in [ "POST", %r{/payment_intents/(\w+)/cancel} ] then [ 200, @payments[$1].merge!(status: "CANCELLED") ]
      in [ "POST", %r{/payment_intents/(\w+)/capture} ]
        payment = @payments[$1]
        return no(says[:capture] || "invalid_status_for_operation") if payment[:status] == "SUCCEEDED" && repeats.exclude?(:capture)

        [ 200, payment.merge!(status: "SUCCEEDED", captured_amount: payment[:captured_amount] + sent["amount"]) ]
      in [ "GET", %r{/payment_intents/(\w+)\z} ] then [ 200, @payments[$1] ]
      in [ "POST", "/api/v1/pa/refunds/create" ] then once(@refunds, sent, :refund, "duplicate_request", "RECEIVED")
      in [ "GET", %r{/pa/refunds\?payment_intent_id=(\w+)} ] then [ 200, { items: @refunds.select { _1[:payment_intent_id] == $1 } } ]
      in [ "GET", "/api/v1/balances/current" ] then [ 200, [ { currency: "SGD", available_amount: balance } ] ]
      in [ "GET", %r{/financial_transactions\?from_created_at=\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ&page_size=100\z} ]
        raise Net::ReadTimeout if rows == :late

        rows.respond_to?(:call) ? [ 200, { items: rows.call(self) } ] : no(rows)
      in [ "POST", "/api/v1/beneficiaries/create" ] then [ 201, { id: "ben_1" }.tap { recipients << "ben_1" } ]
      in [ "POST", %r{/beneficiaries/(\w+)/delete} ] then [ 200, {}.tap { recipients.delete($1) } ]
      in [ "POST", "/api/v1/transfers/create" ] then once(@transfers, sent, :payout, "request_id_duplicate", "SCHEDULED")
      in [ "GET", %r{/transfers\?request_id=} ] then [ 200, { items: @transfers } ]
      end
    end

    def once(made, sent, what, code, status)
      return no(what == :refund ? "amount_above_limit" : "balance_insufficient") if amount_first && too_much?(what, sent)
      return no(says[what] || code) if made.any? { _1[:request_id] == sent["request_id"] } && repeats.exclude?(what)

      made << { id: "#{what}_#{made.size + 1}", request_id: sent["request_id"], payment_intent_id: sent["payment_intent_id"], amount: (sent["amount"] || sent["transfer_amount"]).to_d, status: status }
      [ 201, made.last ]
    end

    def too_much?(what, sent)
      return sent["transfer_amount"].to_d > balance if what == :payout

      back = @refunds.select { _1[:payment_intent_id] == sent["payment_intent_id"] }.sum { _1[:amount] }
      back + sent["amount"].to_d > @payments[sent["payment_intent_id"]][:captured_amount]
    end

    def no(code) = [ 400, { code: code, message: "about the-key and card 4242" } ]
  end

  setup do
    @site = Site.new
    PaymentCard.delete_all
    @card = card(users(:lisa), "cst_first")
  end

  def card(user, consent, **more)
    user.update_columns(airwallex_customer_id: "cus_#{consent}")
    PaymentCard.create!(user: user, consent_id: consent, payment_method_id: "mtd_#{consent}", brand: "visa", last4: "4242", expiry_month: 12, expiry_year: 2040, status: "active", **more)
  end

  # What it printed, and whether all were right.
  def run_checks(env = ENV_ON_TEST_SITE)
    out = StringIO.new
    right = Payments::SandboxChecks.new(env: env, out: out, http: @site.method(:call)).call
    [ out.string, right ]
  end

  # "right", "tell Claude" or "Not tried", for each check.
  def verdicts(said) = said.split(/^\d\. /).drop(1).map { _1[/^   (right|tell Claude|Not tried)/, 1] }

  test "with the documented answers all are right, and nothing private is printed" do
    said, right = run_checks
    assert right, said
    assert_equal %w[right] * 6, verdicts(said)
    assert_includes said, "All 6 are right."
    assert_match(/^   Should come out: no because .*Close to the real case, not the same/, said)
    [ "the-key", "the-client", "the-token", "4242", "cst_", "cus_", users(:lisa).name, users(:lisa).email ].each { assert_not_includes said, _1 }
    assert_equal [ "api.sandbox.airwallex.com" ], @site.requests.map { _1.uri.host }.uniq
    assert_empty @site.recipients, "the made-up bank account is still saved"
  end

  test "another code for a payment taken already is told, and only number 2 is wrong" do
    @site.says[:capture] = "already_captured"
    said, right = run_checks
    assert_not right
    assert_equal [ "right", "tell Claude", "right", "right", "right", "right" ], verdicts(said)
    assert_includes said, "Airwallex said no (already_captured), and S$10.00 taken in all"
    assert_includes said, "Not right yet: 2. Send Claude everything above."
  end

  test "money that moves twice is told each time" do
    @site.repeats = %i[capture refund payout]
    said, right = run_checks
    assert_not right
    assert_equal [ "right", "tell Claude", "tell Claude", "tell Claude", "tell Claude", "tell Claude" ], verdicts(said)
    [ "S$20.00 taken in all", "2 refunds made", "2 payouts made" ].each { assert_includes said, _1 }
  end

  test "other codes for a refund and a payout asked twice are told" do
    @site.says = { refund: "resource_already_exists", payout: "duplicate_request" }
    said, = run_checks
    assert_equal [ "right", "right", "tell Claude", "tell Claude", "tell Claude", "tell Claude" ], verdicts(said)
  end

  test "a no because of the amount, not the number, is told in 5 and 6" do
    @site.amount_first = true
    said, = run_checks
    assert_equal [ "right", "right", "right", "right", "tell Claude", "tell Claude" ], verdicts(said)
    [ "Airwallex said no (amount_above_limit), 1 refund made", "Airwallex said no (balance_insufficient), 1 payout made" ].each { assert_includes said, _1 }
  end

  test "how Airwallex's list names what was made is told in words, and is neither right nor wrong" do
    row = { fee: 0, status: "PENDING", created_at: "2026-12-23T16:08:02+0000", description: "Lisa's card" }
    @site.rows = lambda do |site|
      [ row.merge(source_type: "PAYMENT_ATTEMPT", transaction_type: "PAYMENT", amount: 10, fee: -0.35, net: 9.65, source_id: "att_1"),
        row.merge(source_type: "REFUND", transaction_type: "REFUND", amount: -4, net: -4, source_id: site.refunds.first[:id]),
        row.merge(source_type: "FEE", transaction_type: "FEE", amount: -1, net: -1, source_id: "somebody-elses", created_at: nil) ]
    end
    said, right = run_checks
    assert right, said
    [ "PAYMENT_ATTEMPT, PAYMENT, PENDING, amount 10, fee -0.35, net 9.65, time written as 0000-00-00T00:00:00+0000; source_id is the payment's attempt",
      "REFUND, REFUND, PENDING, amount -4, fee 0, net -4, time written as 0000-00-00T00:00:00+0000; source_id is the refund\n",
      "FEE, FEE, PENDING, amount -1, fee 0, net -1, time written as nothing; source_id is none of these",
      "no row names the payout of number 4 yet" ].each { assert_includes said, "For Claude: #{_1}" }
    assert_not_includes said, "no row names the payment"
    [ "att_1", "int_1", "refund_1", "payout_1", "somebody", "Lisa" ].each { assert_not_includes said, _1 }
    assert_operator said.index("For Claude"), :<, said.index("All 6 are right.")
  end

  test "a list that can't be read doesn't make the run wrong" do
    @site.rows = "unauthorized"
    said, right = run_checks
    assert right, said
    assert_includes said, "For Claude: the rows couldn't be read (Payments::Unavailable, unauthorized)"

    @site.rows = :late
    assert_match(/For Claude: the rows couldn't be read \([\w:]+\)$/, run_checks.first)
  end

  test "a card whose bank asks first is passed over, and with no other the one step is said" do
    @site.asks_first = [ "cst_newest" ]
    travel(1.minute) { card(users(:marcus), "cst_newest") }
    assert run_checks.last

    @card.update!(status: "replaced")
    said, = run_checks
    assert_equal [ "Not tried", "Not tried", "Not tried", "right", "Not tried", "right" ], verdicts(said)
    assert_includes said, "save Airwallex's test card 4035 5010 0000 0008"
  end

  test "a card behind Apple Pay is never used: it can be a real one" do
    @card.update!(wallet: "apple_pay")
    assert_equal "Not tried", verdicts(run_checks.first).first
    assert @site.requests.none? { _1.path.include?("confirm") }
  end

  test "a payout waits until the test account has the money" do
    @site.balance = 9
    said, = run_checks
    assert_equal [ "right", "right", "right", "Not tried", "right", "Not tried" ], verdicts(said)
  end

  test "it never starts where payments are live, off the test server or without keys" do
    [ { "AIRWALLEX_LIVE" => "1" }, { "AIRWALLEX_LIVE" => "0" }, { "HICOACH_STAGING" => nil }, { "AIRWALLEX_API_KEY" => "" } ].each do |change|
      assert_raises(Payments::SandboxChecks::Refused, change.to_s) { run_checks(ENV_ON_TEST_SITE.merge(change)) }
    end
    assert_empty @site.requests
  end

  test "the command says why it didn't run" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("airwallex:checks")
    _, said = capture_io { assert_raises(SystemExit) { Rake::Task["airwallex:checks"].invoke } }
    assert_includes said, "Not run: This only runs on the test server"
  end
end
