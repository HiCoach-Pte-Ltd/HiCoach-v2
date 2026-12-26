module Payments
  # One message from Airwallex (spec, "Airwallex's messages to HiCoach"). Airwallex signs each with
  # the secret of the address it was sent to: the signature is the HMAC-SHA256, in hex, of the
  # x-timestamp header followed by the body exactly as it arrived.
  #
  # A message only says which payment or saved card to look at. What is true is then asked of
  # Airwallex itself, so a message that arrives twice, late or out of order does no harm:
  #
  # - payment_intent.*: the hold it is about is brought in line (Payments::Sync), or the package
  #   purchase or the month of a weekly class it pays for (Packages::Buy.settle, GroupClasses::PayMonth.settle).
  # - payment_consent.disabled: the saved card can no longer be charged, so it stops being the
  #   login's card, and they are told at once what they lose without a new one (Payments::CardStopped).
  # - payment_dispute.*: a student disputed a charge with their bank; it is recorded and the
  #   coach's wallet follows it (Payments::Chargeback). For a package's payment its unused credit
  #   and what the student owes follow it too (Packages::Chargeback).
  # - payout.transfer.*: a payout to a coach moved on (paid, failed); Airwallex is asked where it
  #   stands and the payout and its withdrawal follow (Payouts::Sync).
  #
  # Anything else is ignored.
  class Webhook
    class Rejected < StandardError; end

    # A message older or newer than this is refused, so a copied one can't be sent again later.
    TOLERANCE = 5.minutes

    def self.secret = ENV["AIRWALLEX_WEBHOOK_SECRET"].presence

    def initialize(body:, timestamp:, signature:, now:)
      @body = body.to_s
      @timestamp = timestamp.to_s
      @signature = signature.to_s
      @now = now
    end

    # Raises Rejected for a message that isn't Airwallex's, and Unavailable when Airwallex can't be
    # asked just now (it sends the message again).
    def call
      verify!
      event = parse
      id = event.dig("data", "object", "id").to_s
      name = event["name"].to_s
      if name.start_with?("payment_intent.") then payment_changed(id)
      elsif name == "payment_consent.disabled" then card_stopped(id)
      elsif name.start_with?("payment_dispute.") then Chargeback.new(id, now: @now).call if id.present?
      elsif name.start_with?("payout.transfer.") then payout_changed(event["data"])
      end
      nil
    end

    private

    def verify!
      raise Rejected, "no timestamp" unless @timestamp.match?(/\A\d{10,16}\z/)

      expected = OpenSSL::HMAC.hexdigest("SHA256", self.class.secret, @timestamp + @body)
      raise Rejected, "wrong signature" unless ActiveSupport::SecurityUtils.secure_compare(expected, @signature)
      # x-timestamp is in milliseconds.
      raise Rejected, "too old or too new" if (@now.to_f - (@timestamp.to_i / 1000.0)).abs > TOLERANCE.to_i
    end

    def parse
      event = JSON.parse(@body)
      raise Rejected, "not an event" unless event.is_a?(Hash) && event["data"].is_a?(Hash)

      event
    rescue JSON::ParserError
      raise Rejected, "unreadable"
    end

    # Payments HiCoach doesn't know (a card being saved is one too) are left alone.
    def payment_changed(intent_id)
      return if intent_id.blank?

      payment = CardPayment.find_by(intent_id: intent_id)
      return Sync.new(payment, now: @now).call if payment

      purchase = PackagePurchase.find_by(intent_id: intent_id)
      return Packages::Buy.settle(purchase, now: @now) if purchase

      month = ClassMonth.find_by(intent_id: intent_id)
      GroupClasses::PayMonth.settle(month, now: @now) if month
    end

    # Airwallex's page puts what every message is about under data.object ("Listen for webhook events", read 26 Dec 2026).
    # One with the transfer as the data itself is read too: no real one has been seen. One HiCoach didn't make is left alone.
    def payout_changed(data)
      transfer = data["object"].is_a?(Hash) ? data["object"] : data
      id = transfer["id"].to_s
      request_id = transfer["request_id"].to_s
      payout = Payout.find_by(airwallex_id: id) if id.present?
      payout ||= Payout.find_by(request_id: request_id) if request_id.present?
      ::Payouts::Sync.new(payout, now: @now).call if payout
    end

    def card_stopped(consent_id)
      card = PaymentCard.active.find_by(consent_id: consent_id) if consent_id.present?
      return unless card && Payments.gateway.consent(consent_id).status == "DISABLED"

      # The same message twice at once tells them once.
      card.with_lock do
        next unless card.status == "active"

        card.update!(status: "disabled", replaced_at: @now)
        CardStopped.tell(card, now: @now)
      end
    end
  end
end
