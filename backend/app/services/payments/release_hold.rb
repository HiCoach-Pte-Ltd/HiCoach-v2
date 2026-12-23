module Payments
  # Lets a hold go: the payment is cancelled at Airwallex and nothing is taken from the card (spec,
  # "What happens to the held amount"). A hold that never reached Airwallex just closes. Money already taken is never
  # let go: it stays with a lesson that goes ahead, and becomes credit for one that doesn't (TakenEarly).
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
      let_go
      TakenEarly.let_go(@payment, now: @now) if @payment.held? && @payment.taken_early_at && !(@keep_held && @payment.group_class_place)
      @payment
    rescue Unavailable
      # Airwallex won't cancel a payment whose money it took.
      raise unless TakenEarly.for?(@payment.subject) && @payment.intent_id && Payments.gateway.intent(@payment.intent_id).status == "SUCCEEDED"

      Sync.new(@payment, now: @now).call
      raise unless @payment.taken_early_at || @payment.status == "charged"

      @payment
    end

    private

    def let_go
      @payment.with_lock do
        next unless CardPayment::OPEN_STATUSES.include?(@payment.status) && @payment.taken_early_at.nil?
        next if @keep_held && @payment.held?

        Payments.gateway.release(@payment.intent_id) if @payment.intent_id
        @payment.update!(status: "released", settled_at: @now)
      end
    end
  end
end
