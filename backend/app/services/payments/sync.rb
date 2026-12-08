module Payments
  # Brings HiCoach's record of a hold in line with what Airwallex says about it, after one of
  # Airwallex's messages (Payments::Webhook). Only what Airwallex itself answers is believed.
  #
  # - Held at Airwallex, while HiCoach was still waiting for an answer or for the student's bank:
  #   the hold is recorded as held.
  # - Waiting for the student's bank at Airwallex, while HiCoach was still waiting for an answer:
  #   recorded as needing the student's approval.
  # - Cancelled at Airwallex (most cards drop a hold after 7 days), while HiCoach thought it open:
  #   recorded as released. The lesson then has no hold, and CardHoldsJob places a new one or
  #   cancels the lesson by the usual rules.
  # - Held at Airwallex, though HiCoach had let it go or seen it fail: let go at Airwallex too, so
  #   the student's money isn't kept blocked for nothing.
  #
  # A charge is never made or undone here.
  class Sync
    def initialize(payment, now:)
      @payment = payment
      @now = now
    end

    # The CardPayment. Raises Unavailable when Airwallex can't be asked.
    def call
      return @payment if @payment.intent_id.blank?

      intent = Payments.gateway.intent(@payment.intent_id)
      stray = false
      @payment.with_lock do
        case intent.status
        when "REQUIRES_CAPTURE" then stray = record_held
        when "REQUIRES_CUSTOMER_ACTION" then @payment.update!(status: "needs_action") if @payment.status == "starting"
        when "CANCELLED" then @payment.update!(status: "released", settled_at: @now) if open?
        end
      end
      Payments.gateway.release(@payment.intent_id) if stray
      @payment
    end

    private

    def open? = CardPayment::OPEN_STATUSES.include?(@payment.status)

    # True when Airwallex holds money for a payment HiCoach had given up on.
    def record_held
      if %w[starting needs_action].include?(@payment.status)
        @payment.update!(status: "held", held_at: @now)
        false
      else
        %w[failed released].include?(@payment.status)
      end
    end
  end
end
