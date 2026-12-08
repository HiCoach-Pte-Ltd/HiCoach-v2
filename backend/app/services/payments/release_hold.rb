module Payments
  # Lets a hold go: the payment is cancelled at Airwallex and nothing is taken from the card (spec,
  # "What happens to the held amount"). A hold that never reached Airwallex just closes.
  class ReleaseHold
    def initialize(payment, now:)
      @payment = payment
      @now = now
    end

    # The CardPayment, released. Raises Unavailable when Airwallex can't be reached; the hold stays
    # as it was and CardHoldsJob tries again.
    def call
      @payment.with_lock do
        next @payment unless CardPayment::OPEN_STATUSES.include?(@payment.status)

        Payments.gateway.release(@payment.intent_id) if @payment.intent_id
        @payment.update!(status: "released", settled_at: @now)
        @payment
      end
    end
  end
end
