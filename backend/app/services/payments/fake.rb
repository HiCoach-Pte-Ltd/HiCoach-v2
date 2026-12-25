module Payments
  # Stands in for Airwallex in tests: customers, card set-ups and consents kept in memory.
  class Fake
    attr_reader :disabled, :released, :captured, :recipients, :deleted_recipients, :payouts, :refunds
    # down: nothing answers. decline_with: an Airwallex error code every hold is declined with.
    # needs_action: the bank wants every hold approved by the student.
    # refuse_recipient: no bank account is accepted. keep_recipients: none can be removed just now.
    # balance: what HiCoach's Airwallex account has, in cents. refuse_payout: no transfer is made.
    # transactions: Airwallex's list of what moved, as the test writes it. attempts: a payment's last try, by its id.
    # lose_answer: a charge, a transfer or a refund is made but its answer never arrives.
    # refuse_refund: no money can go back to a card.
    attr_accessor :down, :decline_with, :needs_action, :refuse_recipient, :keep_recipients, :balance, :refuse_payout,
                  :lose_answer, :refuse_refund
    attr_writer :transactions, :attempts

    def initialize
      @count = 0
      @intents = {}
      @consents = {}
      @disputes = {}
      @disabled = []
      @released = []
      @captured = []
      @recipients = {}
      @deleted_recipients = []
      @payouts = {}
      @refunds = {}
      @made = {}
      @orders = {}
      @balance = 10_000_000
      @down = false
    end

    def env = "sandbox"

    def create_customer(_user)
      check!
      "cus_test_#{@count += 1}"
    end

    def card_setup(customer_id)
      check!
      id = "int_test_#{@count += 1}"
      @intents[id] = Intent.new(id: id, status: "REQUIRES_PAYMENT_METHOD", customer_id: customer_id, consent_id: nil, amount_cents: 0,
                                issuer_country: nil)
      CardSetup.new(intent_id: id, client_secret: "secret_#{id}")
    end

    # What Airwallex's card form does in the browser: the card passes its check and is saved.
    # issuer_country: where the card was issued; Singapore unless the test says otherwise.
    def complete_setup(intent_id, brand: "visa", last4: "4242", expiry_month: 12, expiry_year: 2030,
                       status: "VERIFIED", next_triggered_by: "merchant", issuer_country: DOMESTIC, wallet: nil)
      intent = @intents.fetch(intent_id)
      id = "cst_test_#{@count += 1}"
      @consents[id] = Consent.new(id: id, status: status, customer_id: intent.customer_id, next_triggered_by: next_triggered_by,
                                  payment_method_id: "mtd_test_#{@count}", brand: brand, last4: last4,
                                  expiry_month: expiry_month, expiry_year: expiry_year, issuer_country: issuer_country,
                                  wallet: wallet, first_intent_id: intent_id, created_at: Time.current)
      @intents[intent_id] = intent.with(status: "SUCCEEDED", consent_id: id, issuer_country: issuer_country)
      id
    end

    def intent(id)
      check!
      intent = @intents.fetch(id) { raise Unavailable.new("no such payment", code: "resource_not_found", status: 404) }
      intent.status == "SUCCEEDED" ? intent.with(captured_cents: @captured.to_h.fetch(id, intent.amount_cents)) : intent
    end

    def consent(id)
      check!
      @consents.fetch(id) { raise Unavailable.new("no such consent", code: "resource_not_found", status: 404) }
    end

    def consents(customer_id)
      check!
      @consents.values.select { _1.customer_id == customer_id }
    end

    def disable_consent(id)
      check!
      @disabled << id
      @consents[id] = @consents[id].with(status: "DISABLED") if @consents.key?(id)
      nil
    end

    # What happens on Airwallex's side without HiCoach asking: a hold the bank dropped (CANCELLED),
    # an approval the student gave (REQUIRES_CAPTURE), a saved card whose permission ended.
    def intent_becomes(id, status) = @intents[id] = @intents.fetch(id).with(status: status)

    def consent_becomes(id, status, customer_id: "cus_test")
      @consents[id] = Consent.new(id: id, status: status, customer_id: customer_id, next_triggered_by: "merchant",
                                  payment_method_id: nil, brand: "visa", last4: "4242", expiry_month: 12, expiry_year: 2030,
                                  issuer_country: DOMESTIC, wallet: nil)
    end

    # A dispute at Airwallex: opened by the student's bank, then moved on by it or by HiCoach.
    # made_at: when it came, by itself the moment it is first set here.
    def dispute_becomes(id, intent_id:, stage:, status:, amount_cents:, currency: CURRENCY, reason: "FRAUDULENT", respond_by: nil,
                        made_at: @disputes.key?(id) ? @disputes[id].made_at : Time.current)
      @disputes[id] = Dispute.new(id: id, intent_id: intent_id, stage: stage, status: status, amount_cents: amount_cents,
                                  currency: currency, reason: reason, respond_by: respond_by, made_at: made_at)
    end

    # No dispute here has a time: all of them count as changed since.
    def disputes_changed_since(_time)
      check!
      @disputes.keys
    end

    def dispute(id)
      check!
      @disputes.fetch(id) { raise Unavailable, "no such dispute" }
    end

    def create_payment(customer_id:, amount_cents:, order_id:)
      check!
      id = "int_test_#{@count += 1}"
      @intents[id] = Intent.new(id: id, status: "REQUIRES_PAYMENT_METHOD", customer_id: customer_id, consent_id: nil,
                                amount_cents: amount_cents, issuer_country: nil)
      @orders[id] = order_id
      @made[id] = Time.current
      id
    end

    def start_payment(customer_id:, amount_cents:, order_id:)
      id = create_payment(customer_id: customer_id, amount_cents: amount_cents, order_id: order_id)
      CardSetup.new(intent_id: id, client_secret: "secret_#{id}")
    end

    # What Airwallex's form does in the browser once the student's bank approves: the amount is held,
    # on a card issued in issuer_country (the form lets the student type any card).
    def approve(intent_id, issuer_country: DOMESTIC)
      @intents[intent_id] = @intents.fetch(intent_id).with(status: "REQUIRES_CAPTURE", issuer_country: issuer_country)
    end

    def confirm_hold(intent_id, customer_id:, consent_id:)
      check!
      intent = @intents.fetch(intent_id)
      raise Unavailable, "not this customer's payment" unless intent.customer_id == customer_id
      return Hold.new(status: "declined", failure_code: decline_with) if decline_with

      status = needs_action ? "REQUIRES_CUSTOMER_ACTION" : "REQUIRES_CAPTURE"
      @intents[intent_id] = intent.with(status: status, consent_id: consent_id)
      Hold.new(status: needs_action ? "needs_action" : "held", failure_code: nil)
    end

    # The payments held now: [intent id, amount in cents].
    def held = @intents.values.select { _1.status == "REQUIRES_CAPTURE" }.map { [ _1.id, _1.amount_cents ] }

    # captured: [intent id, amount in cents] for each hold the money was taken from. One already taken counts as taken
    # and takes nothing more, as at Airwallex: all that was held, unless HiCoach's own try took it (captured).
    def capture(intent_id, amount_cents)
      check!
      intent = @intents.fetch(intent_id)
      return @captured.to_h.fetch(intent_id, intent.amount_cents) if intent.status == "SUCCEEDED"
      raise Unavailable, "nothing is held" unless intent.status == "REQUIRES_CAPTURE"
      raise Unavailable, "more than was held" if amount_cents > intent.amount_cents

      @intents[intent_id] = intent.with(status: "SUCCEEDED")
      @captured << [ intent_id, amount_cents ]
      raise Unavailable, "the answer was lost" if lose_answer

      nil
    end

    # As Airwallex, it won't cancel a payment whose money was taken.
    def release(intent_id)
      check!
      raise Unavailable.new("the money was taken", code: "invalid_status_for_operation") if @intents.fetch(intent_id).status == "SUCCEEDED"

      @intents[intent_id] = @intents.fetch(intent_id).with(status: "CANCELLED")
      @released << intent_id
      nil
    end

    # refunds: what was asked for each, by its id, with Airwallex's word for where it stands.
    def create_refund(intent_id, amount_cents:, request_id:)
      check!
      raise RefundRefused, "refused" if refuse_refund
      raise Unavailable.new("that request_id was used", code: "duplicate_request") if @refunds.values.any? { _1[:request_id] == request_id }

      taken = @captured.select { _1.first == intent_id }.sum(&:last)
      back = @refunds.values.select { _1[:intent_id] == intent_id && _1[:state] != "FAILED" }.sum { _1[:amount_cents] }
      raise RefundRefused, "amount_above_limit" if back + amount_cents > taken

      id = "rfd_test_#{@count += 1}"
      @refunds[id] = { intent_id: intent_id, amount_cents: amount_cents, request_id: request_id, state: "RECEIVED", failure_reason: nil }
      @made[id] = Time.current
      raise Unavailable, "the answer was lost" if lose_answer

      refund(id)
    end

    def refund(id)
      check!
      made = @refunds.fetch(id) { raise Unavailable, "no such refund" }
      Refund.of(id: id, state: made[:state], failure_reason: made[:failure_reason])
    end

    def find_refund(intent_id, request_id)
      check!
      id, = @refunds.find { |_, made| made[:intent_id] == intent_id && made[:request_id] == request_id }
      id && refund(id)
    end

    def refunds_of(intent_id)
      check!
      @refunds.select { |_, made| made[:intent_id] == intent_id }.map do |id, made|
        RefundMade.new(refund: refund(id), request_id: made[:request_id], amount_cents: made[:amount_cents], made_at: made[:made_at], intent_id: intent_id)
      end
    end

    def refunds_made(from:)
      check!
      @refunds.select { |id, _| @made[id]&.>=(from) }.map do |id, made|
        RefundMade.new(refund: refund(id), request_id: made[:request_id], amount_cents: made[:amount_cents], made_at: @made[id], intent_id: made[:intent_id])
      end
    end

    # A refund staff make in Airwallex's web app: it has no request_id. Its id.
    def refund_in_web_app(intent_id, amount_cents, state: "ACCEPTED")
      id = create_refund(intent_id, amount_cents: amount_cents, request_id: "web_#{@count}").id
      @refunds[id].merge!(request_id: nil, state: state, made_at: Time.current)
      id
    end

    # What happens at Airwallex without HiCoach asking: the card's side accepts a refund, or it fails.
    def refund_becomes(id, state, failure_reason: nil)
      @refunds.fetch(id).merge!(state: state, failure_reason: failure_reason)
    end

    # recipients: what was sent for each saved bank account, by its id.
    def create_recipient(swift_code:, account_number:, account_name:)
      check!
      raise BankAccountRefused, "refused" if refuse_recipient

      id = "ben_test_#{@count += 1}"
      @recipients[id] = { swift_code: swift_code, account_number: account_number, account_name: account_name }
      id
    end

    def delete_recipient(id)
      check!
      raise Unavailable, "not just now" if keep_recipients

      @recipients.delete(id)
      @deleted_recipients << id
      nil
    end

    # payouts: what was asked for each transfer, by its id, with Airwallex's word for where it stands.
    def send_payout(recipient_id:, amount_cents:, request_id:, reference:)
      check!
      raise PayoutRefused, "refused" if refuse_payout
      raise Unavailable.new("that request_id was used", code: "duplicate_request") if @payouts.values.any? { _1[:request_id] == request_id }

      id = "tfr_test_#{@count += 1}"
      @payouts[id] = { recipient_id: recipient_id, amount_cents: amount_cents, request_id: request_id, reference: reference,
                       state: "SCHEDULED", failure_reason: nil }
      @made[id] = Time.current
      @balance -= amount_cents
      raise Unavailable, "the answer was lost" if lose_answer

      payout(id)
    end

    def payout(id)
      check!
      made = @payouts.fetch(id) { raise Unavailable, "no such transfer" }
      Transfer.of(id: id, state: made[:state], failure_reason: made[:failure_reason])
    end

    def find_payout(request_id)
      check!
      id = @payouts.key(@payouts.values.find { _1[:request_id] == request_id })
      id && payout(id)
    end

    # What happens at Airwallex without HiCoach asking: the transfer is paid, or fails with a reason.
    def payout_becomes(id, state, failure_reason: nil)
      @payouts.fetch(id).merge!(state: state, failure_reason: failure_reason)
    end

    def transactions(from:)
      check!
      Array(@transactions).select { _1.at >= from }
    end

    def payments_made(from:)
      check!
      @intents.values.select { @made[_1.id]&.>=(from) }.map do |intent|
        PaymentMade.new(id: intent.id, status: intent.status, order_id: @orders[intent.id].to_s, customer_id: intent.customer_id, amount_cents: intent.amount_cents,
                        taken_cents: @captured.select { |id, _| id == intent.id }.sum(&:last), at: @made[intent.id])
      end
    end

    def payouts_made(from:)
      check!
      @payouts.select { |id, _| @made[id]&.>=(from) }.map do |id, made|
        PayoutMade.new(id: id, status: made[:state], request_id: made[:request_id], recipient_id: made[:recipient_id], amount_cents: made[:amount_cents], reference: made[:reference], at: @made[id])
      end
    end

    def attempt_id(intent_id)
      check!
      @attempts&.fetch(intent_id, nil)
    end

    def balance_cents
      check!
      @balance
    end

    private

    def check!
      raise OutOfReach, "down" if @down
    end
  end
end
