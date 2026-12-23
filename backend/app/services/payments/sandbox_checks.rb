module Payments
  # Six things HiCoach counts on when an answer from Airwallex is lost, tried on Airwallex's test site with money that
  # isn't real: a payment is taken once, and asking twice for the same payment, refund or payout moves nothing more. In
  # 5 and 6 a second one couldn't be paid either, and only "asked before" tells HiCoach that the first was made. They
  # need Airwallex's own answers, which no test of ours has (Payments::Fake is only what we think it does).
  # Run by lib/tasks/airwallex.rake on the test server (docs/deploy/joshua-steps.md, C2). It uses a test card somebody
  # saved there, changes nothing in HiCoach's database, and prints no key, no card and nothing about a person.
  class SandboxChecks
    HOST = URI(Airwallex::SANDBOX).host.freeze
    PAID = 1000
    BACK = 400
    # What Airwallex answers to something it did already. Each page lists the code under "Errors", read 23 Dec 2026:
    # https://www.airwallex.com/docs/api/payments/payment_intents/capture
    CAPTURED_ALREADY = "invalid_status_for_operation".freeze
    # https://www.airwallex.com/docs/api/payments/refunds/create
    REFUNDED_ALREADY = "duplicate_request".freeze
    # https://www.airwallex.com/docs/api/payouts/transfers/create
    SENT_ALREADY = "request_id_duplicate".freeze
    # https://www.airwallex.com/docs/payments/test-and-go-live/test-card-numbers
    ADD_A_CARD = "On the test site, sign in as a student and save Airwallex's test card 4035 5010 0000 0008 (Account, Your card). " \
                 "Then run this again.".freeze

    class Refused < StandardError; end

    # http: what sends a request and returns the response (tests pass their own).
    def initialize(env: ENV, out: $stdout, http: nil)
      raise Refused, "AIRWALLEX_LIVE is set, and this never runs where payments can be real." if env["AIRWALLEX_LIVE"].present?
      raise Refused, "This only runs on the test server (HICOACH_STAGING=1)." unless env["HICOACH_STAGING"] == "1"

      keys = { client_id: env["AIRWALLEX_CLIENT_ID"].presence, api_key: env["AIRWALLEX_API_KEY"].presence }
      raise Refused, "Airwallex's test keys aren't set." unless keys.values.all?

      @out = out
      @http = http || Airwallex.new(**keys).method(:send_request)
      @gateway = Airwallex.new(**keys, http: method(:ask))
    end

    # Prints each check, and returns whether all came out right.
    def call
      @began = Time.current
      @ours = {}
      results = [
        check("A lesson's price is held on a card, then taken", "S$10 is taken, once") { charge },
        check("The same payment is taken a second time", "Airwallex says no (#{CAPTURED_ALREADY}), and S$10 is still all it took") { charge_again },
        check("S$4 is sent back to the card, and asked for twice", "one refund, and no to the second (#{REFUNDED_ALREADY})") { refund_twice },
        check("S$10 is paid out to a bank account, and asked for twice", "one payout, and no to the second (#{SENT_ALREADY})") { pay_out_twice },
        check("All S$10 of a new payment is sent back, and asked for twice", "one refund, and no to the second because it was asked before (#{REFUNDED_ALREADY})") { refund_all_twice },
        check("The payout of number 4 is asked for again, for more than the account holds", "no because it was asked before (#{SENT_ALREADY}). " \
              "Close to the real case, not the same: there the amount stays and the account has less") { pay_out_too_much }
      ]
      show_rows
      wrong = results.each_index.reject { results[_1] }.map { _1 + 1 }
      @out.puts wrong.empty? ? "All #{results.size} are right. Nothing more to do." : "Not right yet: #{wrong.join(', ')}. Send Claude everything above."
      wrong.empty?
    ensure
      # The made-up bank account the payouts went to.
      @gateway.delete_recipient(@recipient) rescue nil if @recipient
    end

    private

    # A check that can't be finished: what is in the way, and the one step that helps.
    class NotTried < StandardError; end

    def check(title, should)
      @number = @number.to_i + 1
      @refusal = nil
      @out.puts "#{@number}. #{title}", "   Should come out: #{should}."
      came, right = yield
      @out.puts "   Came out: #{came}.", (right ? "   right" : "   tell Claude"), ""
      right
    rescue NotTried => e
      @out.puts "   Not tried. #{e.message}", ""
      false
    rescue StandardError => e
      # Never the message: it can repeat what was sent.
      @out.puts "   Came out: it stopped (#{[ e.class.name, (e.status if e.is_a?(Unavailable)), @refusal ].compact.join(', ')}).", "   tell Claude", ""
      false
    end

    def charge
      @intent_id = held_payment
      @gateway.capture(@intent_id, PAID)
      @paid = true
      @ours[@intent_id] = "the payment"
      came = [ "#{status} and #{sgd(taken)} taken", status == "SUCCEEDED" && taken == PAID ]
      @ours[@answer.dig("latest_payment_attempt", "id")] = "the payment's attempt"
      came
    end

    # A payment held on the first saved test card that says yes without its bank's approval. The newest first, and no more
    # than five. One saved through Apple Pay or Google Pay is left out: a real card can be behind it.
    def held_payment
      cards = PaymentCard.active.where(wallet: nil).joins(:user).where.not(users: { airwallex_customer_id: nil }).order(created_at: :desc).limit(5)
      cards.each do |card|
        customer = card.user.airwallex_customer_id
        intent = @gateway.create_payment(customer_id: customer, amount_cents: PAID, order_id: "check-#{SecureRandom.uuid}")
        return intent if @gateway.confirm_hold(intent, customer_id: customer, consent_id: card.consent_id).status == "held"

        @gateway.release(intent)
      end
      raise NotTried, "No saved test card said yes. #{ADD_A_CARD}"
    end

    def charge_again
      raise NotTried, "It needs number 1." unless @paid

      refused = refusal { @gateway.capture(@intent_id, PAID) }
      [ "#{said(refused)}, and #{sgd(taken)} taken in all", refused == CAPTURED_ALREADY && taken == PAID ]
    end

    def refund_twice
      raise NotTried, "It needs number 1." unless @paid

      ask_twice_for_refund(@intent_id, BACK) { |id, request_id| @ours.merge!(id => "the refund", request_id => "the refund's request number") }
    end

    # With nothing left to send back, Airwallex could also say "too much" (amount_above_limit).
    def refund_all_twice
      raise NotTried, "It needs number 1." unless @paid

      intent_id = held_payment
      @gateway.capture(intent_id, PAID)
      ask_twice_for_refund(intent_id, PAID)
    end

    def ask_twice_for_refund(intent_id, cents)
      request_id = SecureRandom.uuid
      first = @gateway.create_refund(intent_id, amount_cents: cents, request_id: request_id)
      yield first.id, request_id if block_given?
      refused = refusal { @gateway.create_refund(intent_id, amount_cents: cents, request_id: request_id) }
      found = @gateway.find_refund(intent_id, request_id)
      made = @answer["items"].size
      [ "#{said(refused)}, #{made} #{'refund'.pluralize(made)} made, and #{found&.id == first.id ? 'HiCoach finds it' : "HiCoach doesn't find it"}",
        refused == REFUNDED_ALREADY && made == 1 && found&.id == first.id ]
    end

    # To a made-up account, saved for this and removed at the end.
    def pay_out_twice
      raise NotTried, "The test account holds less than S$10 to pay out from. Tell Claude." if @gateway.balance_cents < PAID

      @recipient = @gateway.create_recipient(swift_code: "DBSSSGSG", account_number: "0012345678", account_name: "Coach Sample")
      @payout = SecureRandom.uuid
      @first = pay_out(PAID)
      @ours.merge!(@first.id => "the payout", @payout => "the payout's request number")
      refused = refusal { pay_out(PAID) }
      payouts_made(refused)
    end

    # The account can't be emptied for this, as the next run needs its money, so the repeat asks for more than it holds.
    # Airwallex could then also say "not enough money" (balance_insufficient).
    def pay_out_too_much
      raise NotTried, "It needs number 4." unless @first

      too_much = @gateway.balance_cents + PAID
      payouts_made(refusal { pay_out(too_much) })
    end

    def pay_out(cents)
      @gateway.send_payout(recipient_id: @recipient, amount_cents: cents, request_id: @payout, reference: "HiCoach check")
    end

    def payouts_made(refused)
      found = @gateway.find_payout(@payout)
      made = @answer["items"].count { _1["request_id"] == @payout }
      [ "#{said(refused)}, #{made} #{'payout'.pluralize(made)} made, and #{found&.id == @first.id ? 'HiCoach finds it' : "HiCoach doesn't find it"}",
        refused == SENT_ALREADY && made == 1 && found&.id == @first.id ]
    end

    # Not a check: how Airwallex's list of money movements names what 1, 3 and 4 made, which its page doesn't say
    # (https://www.airwallex.com/docs/api/business_accounts/financial_transactions). In words, never an id. A row can come
    # later than this looks, and nothing here makes the run wrong. 5 makes a payment and a refund too: "none of these".
    def show_rows
      return if @ours.empty?

      @refusal = nil
      rows = @gateway.send(:get, "/api/v1/financial_transactions?from_created_at=#{@began.utc.strftime('%Y-%m-%dT%H:%M:%SZ')}&page_size=100")["items"]
      for_claude("the rows below are neither right nor wrong")
      rows.first(20).each { for_claude(row_in_words(_1)) }
      { "payment" => "1", "refund" => "3", "payout" => "4" }.each do |what, number|
        made = @ours.values.grep(/\Athe #{what}/)
        for_claude("no row names the #{what} of number #{number} yet") if made.any? && rows.none? { _1["source_id"].present? && made.include?(@ours[_1["source_id"]]) }
      end
    rescue StandardError => e
      for_claude("the rows couldn't be read (#{[ e.class.name, @refusal ].compact.join(', ')})")
    ensure
      @out.puts
    end

    def row_in_words(row)
      words = row.values_at("source_type", "transaction_type", "status").map { _1.to_s[/\A\w{1,60}\z/] || "nothing" }
      sums = %w[amount fee net].map { |name| "#{name} #{row[name].is_a?(Numeric) ? row[name] : 'nothing'}" }
      time = row["created_at"].to_s[/\A[\dTZ:.+ -]{1,40}\z/]&.gsub(/\d/, "0") || "nothing"
      "#{(words + sums).join(', ')}, time written as #{time}; source_id is #{(row['source_id'].present? && @ours[row['source_id']]) || 'none of these'}"
    end

    def for_claude(words) = @out.puts("   For Claude: #{words}")

    # Airwallex's code for the no it gave in the block; nil when it said yes.
    def refusal
      @refusal = nil
      begin
        yield
      rescue Unavailable, RefundRefused, PayoutRefused
        raise if @refusal.nil?
      end
      @refusal
    end

    def said(code) = code ? "Airwallex said no (#{code})" : "Airwallex said yes again"

    def sgd(cents) = format("S$%.2f", cents / 100.0)

    # As Airwallex has the payment now.
    def status = @gateway.intent(@intent_id).status

    def taken
      @gateway.intent(@intent_id)
      (BigDecimal(@answer["captured_amount"].to_s.presence || "0") * 100).to_i
    end

    # Every request goes through here, and none to anywhere but the test site.
    def ask(request)
      raise Refused, "a request to #{request.uri.host}" unless request.uri.host == HOST

      response = @http.call(request)
      @answer = JSON.parse(response.body.presence || "{}") rescue {}
      @refusal = @answer["code"].to_s[/\A\w{1,60}\z/] || "no code" unless response.is_a?(Net::HTTPSuccess)
      response
    end
  end
end
