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
  # - Held at Airwallex after the student's bank approved it, but on a card that isn't Singapore's
  #   (Airwallex's form lets a student type any card): recorded as failed and let go at once. Only
  #   cards issued in Singapore are taken (decided 9 Dec 2026).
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
        when "REQUIRES_CAPTURE" then stray = record_held(intent)
        when "REQUIRES_CUSTOMER_ACTION" then @payment.update!(status: "needs_action") if @payment.status == "starting"
        when "CANCELLED" then @payment.update!(status: "released", settled_at: @now) if open?
        end
      end
      Payments.gateway.release(@payment.intent_id) if stray
      @payment
    end

    private

    def open? = CardPayment::OPEN_STATUSES.include?(@payment.status)

    NOT_SINGAPORE = "card_not_singapore".freeze

    # True when Airwallex holds money HiCoach won't keep held: for a payment it had given up on, or
    # on a card it doesn't take.
    def record_held(intent)
      if @payment.status == "needs_action" && !card_taken?(intent)
        @payment.update!(status: "failed", failure_code: NOT_SINGAPORE, settled_at: @now)
        true
      elsif %w[starting needs_action].include?(@payment.status)
        @payment.update!(status: "held", held_at: @now)
        false
      else
        %w[failed released].include?(@payment.status)
      end
    end

    # The card the student's bank approved the payment on: one issued in Singapore or, when Airwallex
    # doesn't say where, the saved card itself, which was checked when it was saved.
    def card_taken?(intent)
      return Payments.card_allowed?(intent.issuer_country) if intent.issuer_country

      intent.consent_id.present? && intent.consent_id == @payment.payment_card.consent_id
    end
  end
end
