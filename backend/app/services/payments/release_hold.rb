module Payments
  # Lets a hold go: the payment is cancelled at Airwallex and nothing is taken from the card (spec,
  # "What happens to the held amount"). A hold that never reached Airwallex just closes.
  class ReleaseHold
    # keep_held: leave a hold that is held as it is, and only close one still waiting.
    def initialize(payment, now:, keep_held: false)
      @payment = payment
      @now = now
      @keep_held = keep_held
    end

    # The CardPayment, released. Raises Unavailable when Airwallex can't be reached; the hold stays
    # as it was and CardHoldsJob tries again.
    def call
      @payment.with_lock do
        next @payment unless CardPayment::OPEN_STATUSES.include?(@payment.status)
        next @payment if @keep_held && @payment.held?

        Payments.gateway.release(@payment.intent_id) if @payment.intent_id
        @payment.update!(status: "released", settled_at: @now)
        @payment
      end
    end
  end
end
