require "net/http"

module Payments
  # Airwallex's Payments API (https://www.airwallex.com/docs/api). Signs in with the client id and
  # API key for a token that lasts 30 minutes, and keeps it until shortly before it runs out.
  # Nothing here ever holds a card number: the card form in the browser sends it to Airwallex.
  class Airwallex
    SANDBOX = "https://api.sandbox.airwallex.com".freeze
    LIVE = "https://api.airwallex.com".freeze
    # Airwallex's error codes that mean the card or its bank said no (its docs, "Error codes"). Any
    # other refusal is a fault to try again or fix, never a reason to cancel a lesson.
    DECLINES = %w[issuer_declined provider_declined risk_declined authentication_declined 3ds_not_supported
                  no_3ds_liability_shift card_brand_not_supported].freeze
    # Airwallex's types of payment method that stand for a card, and what HiCoach calls them (PaymentCard).
    WALLETS = { "applepay" => "apple_pay", "googlepay" => "google_pay" }.freeze

    # The version of Airwallex's API the payout calls are written for (the x-api-version header).
    # Their addresses and field names differ between versions: before 2024-09-27 a recipient was
    # removed at /beneficiaries/delete/{id}, and /transfers meant something else.
    PAYOUTS_VERSION = "2025-06-30".freeze

    CONSENT_PAGES = 20
    # Of 100 each, in LostHours: more than HiCoach makes in the 7 days a database can go back to the second.
    LIST_PAGES = 100

    # http: what sends a request and returns the response (tests pass their own).
    def initialize(client_id:, api_key:, live: false, http: nil)
      @client_id = client_id
      @api_key = api_key
      @live = live
      @base = live ? LIVE : SANDBOX
      @http = http || method(:send_request)
      @lock = Mutex.new
    end

    def env = @live ? "prod" : "sandbox"

    # Airwallex knows the login only by HiCoach's id for it: no name, email or phone number is sent.
    def create_customer(user)
      post("/api/v1/pa/customers/create", request_id: SecureRandom.uuid, merchant_customer_id: user.id).fetch("id")
    end

    def card_setup(customer_id)
      answer = post("/api/v1/pa/payment_intents/create", request_id: SecureRandom.uuid, amount: 0, currency: CURRENCY,
                                                         merchant_order_id: "card-#{SecureRandom.uuid}", customer_id: customer_id)
      CardSetup.new(intent_id: answer.fetch("id"), client_secret: answer.fetch("client_secret"))
    end

    def intent(id)
      answer = get("/api/v1/pa/payment_intents/#{path_part(id)}")
      consent_id = answer["payment_consent_id"] || answer.dig("latest_payment_attempt", "payment_consent_id")
      Intent.new(id: answer.fetch("id"), status: answer["status"], customer_id: answer["customer_id"], consent_id: consent_id,
                 amount_cents: (BigDecimal(answer["amount"].to_s.presence || "0") * 100).to_i,
                 issuer_country: country(card_in(answer.dig("latest_payment_attempt", "payment_method"))),
                 captured_cents: (cents(answer["captured_amount"]) if answer["status"] == "SUCCEEDED" && answer["captured_amount"]))
    end

    def consent(id) = consent_from(get("/api/v1/pa/payment_consents/#{path_part(id)}"))

    # Every permission a customer ever gave, ended ones too, a page of 100 at a time. More pages than anyone
    # has is an answer that can't be right, so nothing is done with it.
    def consents(customer_id)
      (0...CONSENT_PAGES).each_with_object([]) do |page, all|
        answer = get("/api/v1/pa/payment_consents?customer_id=#{path_part(customer_id)}&page_num=#{page}&page_size=100")
        raise Unavailable, "Airwallex's list of permissions can't be read" unless answer.is_a?(Hash) && answer["items"].is_a?(Array)

        all.concat(answer["items"].map { consent_from(_1) })
        return all unless answer["has_more"]
      end
      raise Unavailable, "Airwallex's list of permissions doesn't end"
    end

    # Ends HiCoach's permission to charge a saved card. One that has ended already counts as ended (an
    # earlier try whose answer never arrived).
    def disable_consent(id)
      post("/api/v1/pa/payment_consents/#{path_part(id)}/disable", request_id: SecureRandom.uuid)
      nil
    rescue Unavailable
      raise unless consent(id).status == "DISABLED"

      nil
    end

    # A payment for a lesson, not yet held: confirm_hold asks the card for it.
    def create_payment(customer_id:, amount_cents:, order_id:)
      post("/api/v1/pa/payment_intents/create", request_id: SecureRandom.uuid, amount: amount_cents / 100.0,
                                                 currency: CURRENCY, merchant_order_id: order_id, customer_id: customer_id,
                                                 descriptor: DESCRIPTOR).fetch("id")
    end

    # The same payment, for the student to complete in Airwallex's form in the browser, where their
    # bank can approve it with them (the form is told to hold the amount, not take it).
    def start_payment(customer_id:, amount_cents:, order_id:)
      answer = post("/api/v1/pa/payment_intents/create", request_id: SecureRandom.uuid, amount: amount_cents / 100.0,
                                                         currency: CURRENCY, merchant_order_id: order_id,
                                                         customer_id: customer_id, descriptor: DESCRIPTOR)
      CardSetup.new(intent_id: answer.fetch("id"), client_secret: answer.fetch("client_secret"))
    end

    # Asks the saved card to set the amount aside without taking it (auto_capture false), with the
    # student absent. The card's saved permission (its PaymentConsent) says both which card and that
    # HiCoach may charge it alone, so nothing else is sent: with the permission's id, Airwallex
    # refuses a request that also has triggered_by ("triggered_by should not be set", 9 Dec 2026).
    def confirm_hold(intent_id, customer_id:, consent_id:)
      body = { request_id: SecureRandom.uuid, customer_id: customer_id, payment_consent_id: consent_id,
               payment_method_options: { card: { auto_capture: false } } }
      status = post("/api/v1/pa/payment_intents/#{path_part(intent_id)}/confirm", body)["status"]
      case status
      when "REQUIRES_CAPTURE" then Hold.new(status: "held", failure_code: nil)
      when "REQUIRES_CUSTOMER_ACTION" then Hold.new(status: "needs_action", failure_code: nil)
      else raise Unavailable, "Airwallex left the hold as #{status.to_s.first(40)}"
      end
    rescue Unavailable => e
      raise unless DECLINES.include?(e.code)

      Hold.new(status: "declined", failure_code: e.code)
    end

    # Takes the money from a hold: all of it or less, never more. One Airwallex has already taken
    # counts as taken: an earlier try whose answer never arrived, or all of it, before HiCoach asked. Then the answer is
    # the cents it says were taken, or nil when it doesn't say.
    def capture(intent_id, amount_cents)
      post("/api/v1/pa/payment_intents/#{path_part(intent_id)}/capture", request_id: SecureRandom.uuid, amount: amount_cents / 100.0)
      nil
    rescue Unavailable => e
      raise unless e.code == "invalid_status_for_operation"

      now = intent(intent_id)
      raise unless now.status == "SUCCEEDED"

      now.captured_cents
    end

    # Lets a hold go. One Airwallex has already cancelled counts as let go.
    def release(intent_id)
      post("/api/v1/pa/payment_intents/#{path_part(intent_id)}/cancel", request_id: SecureRandom.uuid)
      nil
    rescue Unavailable => e
      raise unless e.code == "invalid_status_for_operation" && intent(intent_id).status == "CANCELLED"

      nil
    end

    # Sends money back to the card it was taken from: all of the payment or part of it.
    def create_refund(intent_id, amount_cents:, request_id:)
      refund_from(post("/api/v1/pa/refunds/create", request_id: request_id, payment_intent_id: intent_id, amount: amount_cents / 100.0))
    rescue Unavailable => e
      raise if e.status != 400 || REQUEST_USED.include?(e.code)

      raise RefundRefused, e.message
    end

    def refund(id) = refund_from(get("/api/v1/pa/refunds/#{path_part(id)}"))

    def find_refund(intent_id, request_id) = refunds_of(intent_id).find { _1.request_id == request_id }&.refund

    def refunds_of(intent_id)
      found = get("/api/v1/pa/refunds?payment_intent_id=#{path_part(intent_id)}&page_size=100")
      Array(found.is_a?(Hash) ? found["items"] : nil).map { refund_made(_1) }
    end

    def dispute(id)
      answer = get("/api/v1/pa/payment_disputes/#{path_part(id)}")
      reason = answer["reason"].is_a?(Hash) ? answer["reason"] : {}
      Dispute.new(id: answer.fetch("id"), intent_id: answer["payment_intent_id"], stage: answer["stage"].to_s,
                  status: answer["status"].to_s, currency: answer["currency"].to_s,
                  amount_cents: cents(answer["amount"]),
                  reason: (reason["type"].presence || reason["description"]).to_s.first(200).presence,
                  respond_by: time(answer["due_at"]), made_at: time(answer["created_at"]))
    end

    # shortcut: one page, of the most Airwallex gives. Read the next ones when 1,000 disputes can change in 90 days.
    # Half a list is Unavailable, as in listed: it would read as if the rest weren't there.
    def disputes_changed_since(time)
      found = get("/api/v1/pa/payment_disputes?from_updated_at=#{time.utc.iso8601}&size=1000")
      items = found["items"] if found.is_a?(Hash)
      raise Unavailable, "a list that can't be read" unless items.is_a?(Array)
      raise Unavailable, "more than is read at once" if items.size >= 1000

      # nil for one without an id, so that the others are still heard of.
      items.map { _1["id"].presence if _1.is_a?(Hash) }
    end

    # Saves a coach's Singapore bank account with Airwallex as someone to pay out to, by instant
    # transfer (FAST) in Singapore dollars. The account number goes to Airwallex and is kept nowhere
    # in HiCoach. Airwallex asks for a person's first and last name as well as the name on the
    # account, so the name is sent both ways.
    def create_recipient(swift_code:, account_number:, account_name:)
      first, _, last = account_name.rpartition(" ")
      post("/api/v1/beneficiaries/create", version: PAYOUTS_VERSION,
           beneficiary: { type: "BANK_ACCOUNT", entity_type: "PERSONAL",
                          first_name: first.presence || last, last_name: last,
                          bank_details: { account_currency: CURRENCY, account_name: account_name,
                                          account_number: account_number, swift_code: swift_code,
                                          bank_country_code: "SG", local_clearing_system: "FAST" } },
           transfer_methods: [ "LOCAL" ]).fetch("id")
    rescue Unavailable => e
      # 400 is Airwallex's answer to details it won't take.
      raise unless e.status == 400

      raise BankAccountRefused, e.message
    end

    def delete_recipient(id)
      call(Net::HTTP::Post, "/api/v1/beneficiaries/#{path_part(id)}/delete", version: PAYOUTS_VERSION)
      nil
    end

    # Sends money from HiCoach's Airwallex balance to a saved bank account, by local transfer in
    # Singapore dollars. Airwallex makes one transfer for one request_id.
    def send_payout(recipient_id:, amount_cents:, request_id:, reference:)
      transfer(post("/api/v1/transfers/create", version: PAYOUTS_VERSION,
                                                beneficiary_id: recipient_id, request_id: request_id, reference: reference,
                                                transfer_amount: format("%.2f", amount_cents / 100.0), transfer_currency: CURRENCY,
                                                source_currency: CURRENCY, transfer_method: "LOCAL",
                                                reason: "professional_business_services"))
    rescue Unavailable => e
      raise if e.status != 400 || REQUEST_USED.include?(e.code)

      raise PayoutRefused, e.message
    end

    def payout(id) = transfer(get("/api/v1/transfers/#{path_part(id)}", version: PAYOUTS_VERSION))

    def find_payout(request_id)
      found = get("/api/v1/transfers?request_id=#{path_part(request_id)}", version: PAYOUTS_VERSION)
      item = Array(found.is_a?(Hash) ? found["items"] : nil).find { _1["request_id"] == request_id }
      item && transfer(item)
    end

    # shortcut: 50 pages of 1,000. Read shorter stretches of time when a month has more lines than that.
    TRANSACTION_PAGES = 50

    def transactions(from:)
      (0...TRANSACTION_PAGES).each_with_object([]) do |page, lines|
        found = get("/api/v1/financial_transactions?from_created_at=#{from.utc.iso8601}&page_num=#{page}&page_size=1000")
        raise Unavailable, "a list that can't be read" unless found.is_a?(Hash) && found["items"].is_a?(Array)

        lines.concat(found["items"].reject { _1["status"] == "CANCELLED" }.map { transaction(_1) })
        return lines unless found["has_more"]
      end
      raise Unavailable, "more lines than are read at once"
    end

    def payments_made(from:)
      listed("/api/v1/pa/payment_intents?from_created_at=#{from.utc.iso8601}", size: 100, more: "has_more") { |_, page| "page_num=#{page}" }.map do |item|
        PaymentMade.new(id: item.fetch("id"), status: item["status"], order_id: item["merchant_order_id"].to_s, customer_id: item["customer_id"],
                        amount_cents: cents(item["amount"]), taken_cents: cents(item["captured_amount"] || item["amount"]), at: utc(item))
      end
    end

    # Its pages have bookmarks in place of numbers, and hold 2,000 unless asked for fewer (Airwallex's Transfers page, 23 Dec 2026).
    def payouts_made(from:)
      listed("/api/v1/transfers?from_created_at=#{from.utc.iso8601}", size: 1000, more: "page_after", version: PAYOUTS_VERSION) do |bookmark, _|
        "page=#{URI.encode_www_form_component(bookmark)}"
      end.map do |item|
        PayoutMade.new(id: item.fetch("id"), status: item["status"], request_id: item["request_id"], recipient_id: item["beneficiary_id"],
                       amount_cents: cents(item["transfer_amount"]), reference: item["reference"], at: utc(item))
      end
    end

    # By the day of the refund, whatever the day of its payment. Its pages count from 0 (Airwallex's "List all Refunds" page, 25 Dec 2026).
    def refunds_made(from:)
      listed("/api/v1/pa/refunds?from_created_at=#{from.utc.iso8601}", size: 100, more: "has_more") { |_, page| "page_num=#{page}" }.map { refund_made(_1) }
    end

    def attempt_id(intent_id) = get("/api/v1/pa/payment_intents/#{path_part(intent_id)}").dig("latest_payment_attempt", "id")

    def balance_cents
      row = Array(get("/api/v1/balances/current")).find do |balance|
        balance["currency"] == CURRENCY && balance.fetch("account_type", "cash").to_s.casecmp?("cash")
      end
      (BigDecimal((row && row["available_amount"]).to_s.presence || "0") * 100).to_i
    end

    private

    # Every page of one of Airwallex's lists, each thing in it once, or Unavailable: half a list would read as if the rest
    # weren't there. `more` is the field that says whether a page follows. The block is given it and the next page's
    # number, and says how to ask for that page.
    def listed(path, size:, more:, version: nil)
      all = {}
      asks = nil
      (1..LIST_PAGES).each do |following|
        found = get([ path, "page_size=#{size}", asks ].compact.join("&"), version: version)
        items = found["items"] if found.is_a?(Hash)
        # A full page that doesn't say whether more follow may have left some out.
        raise Unavailable, "a list that can't be read" if !items.is_a?(Array) || (items.size >= size && !found.key?(more))

        # Something new moves the others to the next page while this reads, so one can come twice. The later answer counts.
        items.each { all[it.fetch("id")] = it }
        return all.values if items.empty? || found[more].blank?

        asks = yield(found[more], following)
      end
      raise Unavailable, "more than is read at once"
    end

    # Its times have been seen without a time zone (Airwallex's own example): those are read as UTC.
    def transaction(item)
      Transaction.new(source_id: item["source_id"], type: item["transaction_type"].to_s, currency: item["currency"],
                      amount_cents: cents(item["amount"]), fee_cents: item["fee"] && cents(item["fee"]),
                      at: utc(item))
    end

    def utc(item) = ActiveSupport::TimeZone["UTC"].parse(item["created_at"].to_s)

    # Airwallex gives its reason for a failure as "90101: Invalid account name/number".
    def transfer(answer)
      reason = answer["failure_reason"]
      reason = reason.values.join(": ") if reason.is_a?(Hash)
      Transfer.of(id: answer.fetch("id"), state: answer["status"], failure_reason: reason.to_s.first(200).presence)
    end

    def refund_made(item)
      RefundMade.new(refund: refund_from(item), request_id: item["request_id"], amount_cents: cents(item["amount"]), made_at: time(item["created_at"]),
                     intent_id: item["payment_intent_id"])
    end

    def refund_from(answer)
      details = answer["failure_details"]
      reason = details.values_at("code", "message").compact.join(": ") if details.is_a?(Hash)
      Refund.of(id: answer.fetch("id"), state: answer["status"], failure_reason: reason.to_s.first(200).presence)
    end

    def consent_from(answer)
      card = card_in(answer["payment_method"])
      Consent.new(id: answer.fetch("id"), status: answer["status"], customer_id: answer["customer_id"],
                  next_triggered_by: answer["next_triggered_by"], payment_method_id: answer.dig("payment_method", "id"),
                  brand: card["brand"], last4: card["last4"], expiry_month: card["expiry_month"].to_i,
                  expiry_year: card["expiry_year"].to_i, issuer_country: country(card),
                  wallet: WALLETS[answer.dig("payment_method", "type")], first_intent_id: answer["initial_payment_intent_id"],
                  created_at: (time(answer["created_at"]) if answer["created_at"]))
    end

    # The card behind a payment method: typed into the form, or the one Apple Pay or Google Pay stands for
    # (Airwallex's official Node library, 2.1.0-beta.5: applepay.tokenized_card and googlepay.tokenized_card, with
    # the same fields as card).
    def card_in(method)
      return {} unless method.is_a?(Hash)

      method["card"] || method.dig("applepay", "tokenized_card") || method.dig("googlepay", "tokenized_card") || {}
    end

    # Where a card was issued, as Airwallex's two-letter code; nil when it gives none.
    def country(card)
      code = card["issuer_country_code"].to_s.strip.upcase
      code.match?(/\A[A-Z]{2}\z/) ? code : nil
    end

    def cents(amount) = (BigDecimal(amount.to_s.presence || "0") * 100).to_i

    def time(text)
      Time.zone.parse(text.to_s)
    rescue ArgumentError
      nil
    end

    # An id goes into the address, so it may only be what Airwallex's ids are made of.
    def path_part(id)
      raise Unavailable, "not an Airwallex id" unless id.to_s.match?(/\A[A-Za-z0-9_-]{1,80}\z/)

      id
    end

    def get(path, version: nil) = call(Net::HTTP::Get, path, version: version)
    def post(path, body = nil, version: nil, **fields) = call(Net::HTTP::Post, path, body || fields, version: version)

    def call(verb, path, body = nil, version: nil)
      request = verb.new(URI("#{@base}#{path}"))
      request["Authorization"] = "Bearer #{token}"
      request["x-api-version"] = version if version
      if body
        request["Content-Type"] = "application/json"
        request.body = body.to_json
      end
      parse(@http.call(request), explain: path.start_with?("/api/v1/pa/"))
    end

    def token
      @lock.synchronize do
        next @token if @token && Time.current < @token_until

        request = Net::HTTP::Post.new(URI("#{@base}/api/v1/authentication/login"))
        request["x-client-id"] = @client_id
        request["x-api-key"] = @api_key
        answer = parse(@http.call(request))
        @token_until = expiry(answer["expires_at"]) - 2.minutes
        @token = answer.fetch("token")
      end
    end

    def expiry(text)
      Time.zone.parse(text.to_s) || 20.minutes.from_now
    rescue ArgumentError
      20.minutes.from_now
    end

    # Only Airwallex's error code and the name of the request field it faults go into the message
    # (and so the logs), never the rest of the body. explain: Airwallex's own sentence is added, for
    # card payments only, whose requests hold ids and amounts and nothing about a person. A payout's
    # can repeat a bank account number.
    def parse(response, explain: false)
      body = JSON.parse(response.body.presence || "{}")
      unless response.is_a?(Net::HTTPSuccess)
        code = body.is_a?(Hash) ? body["code"].to_s.presence : nil
        field = body.is_a?(Hash) ? body["source"].to_s[/\A[\w.\[\]]{1,60}\z/] : nil
        said = [ "Airwallex answered #{response.code}", code, field && "(#{field})" ].compact.join(" ")
        why = explain && body.is_a?(Hash) ? body["message"].to_s.squish.first(200).presence : nil
        said = "#{said}: #{why}" if why
        status = response.code.to_i
        ours = status >= 500 || [ 401, 429 ].include?(status)
        raise (ours ? OutOfReach : Unavailable).new(said, code: code, status: status)
      end

      body
    rescue JSON::ParserError
      raise OutOfReach, "Airwallex answered #{response.code} with something unreadable"
    end

    def send_request(request)
      uri = request.uri
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 20) { _1.request(request) }
    rescue Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError => e
      raise OutOfReach, "Airwallex couldn't be reached (#{e.class})"
    end
  end
end
