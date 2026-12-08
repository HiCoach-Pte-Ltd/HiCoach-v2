module Payments
  # Stands in for Airwallex in tests: customers, card set-ups and consents kept in memory.
  class Fake
    attr_reader :disabled
    attr_accessor :down

    def initialize
      @count = 0
      @intents = {}
      @consents = {}
      @disabled = []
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
      @intents[id] = Intent.new(id: id, status: "REQUIRES_PAYMENT_METHOD", customer_id: customer_id, consent_id: nil, amount_cents: 0)
      CardSetup.new(intent_id: id, client_secret: "secret_#{id}")
    end

    # What Airwallex's card form does in the browser: the card passes its check and is saved.
    def complete_setup(intent_id, brand: "visa", last4: "4242", expiry_month: 12, expiry_year: 2030,
                       status: "VERIFIED", next_triggered_by: "merchant")
      intent = @intents.fetch(intent_id)
      id = "cst_test_#{@count += 1}"
      @consents[id] = Consent.new(id: id, status: status, customer_id: intent.customer_id, next_triggered_by: next_triggered_by,
                                  payment_method_id: "mtd_test_#{@count}", brand: brand, last4: last4,
                                  expiry_month: expiry_month, expiry_year: expiry_year)
      @intents[intent_id] = intent.with(status: "SUCCEEDED", consent_id: id)
      id
    end

    def intent(id)
      check!
      @intents.fetch(id) { raise Unavailable, "no such payment" }
    end

    def consent(id)
      check!
      @consents.fetch(id) { raise Unavailable, "no such consent" }
    end

    def disable_consent(id)
      check!
      @disabled << id
      nil
    end

    private

    def check!
      raise Unavailable, "down" if @down
    end
  end
end
