module Payments
  # Asks Airwallex to send a CardRefund back to the card, and later what came of it. Airwallex is
  # first asked whether it already has one for this request_id (an earlier try whose answer was
  # lost), so money never goes back twice. Raises Unavailable when Airwallex can't be reached: the
  # refund stays as it is and CardRefundsJob tries again. One whose payment the student's bank has isn't sent
  # (Chargeback.why_no_refund): it fails, so that staff see it.
  class SendRefund
    DISPUTED = "The payment was disputed with the bank before the refund was sent".freeze

    # Sends a refund that failed once more. Raises Admin::Refused.
    def self.again!(refund, by:)
      raise Admin::Refused, "Only staff named to approve payouts can send money back." unless StaffMember.approves_payouts?(by)

      refund.with_lock do
        raise Admin::Refused, "That refund isn't waiting to be sent again." unless refund.failed?
        if (why = Chargeback.why_no_refund(refund)) then raise Admin::Refused, why end

        refund.update!(status: "starting", request_id: SecureRandom.uuid, airwallex_id: nil, airwallex_status: nil, failure_reason: nil)
      end
      CardRefundsJob.perform_later
      refund
    end

    def initialize(refund)
      @refund = refund
    end

    # The CardRefund.
    def call
      @refund.with_lock do
        case @refund.status
        when "starting" then record(find || create)
        when "sent" then record(Payments.gateway.refund(@refund.airwallex_id))
        end
      end
      @refund
    end

    private

    def intent_id = @refund.intent_id
    def find = Payments.gateway.find_refund(intent_id, @refund.request_id)

    # The Refund; nil once it has been recorded as refused.
    def create
      if Chargeback.why_no_refund(@refund)
        @refund.update!(status: "failed", failure_reason: DISPUTED)
        return
      end

      Payments.gateway.create_refund(intent_id, amount_cents: @refund.amount_cents, request_id: @refund.request_id)
    rescue RefundRefused => e
      # A refusal can also mean another try got there first.
      made = find
      return made if made

      Rails.logger.warn("Card refund #{@refund.id} refused: #{e.message}")
      @refund.update!(status: "failed", failure_reason: "Airwallex wouldn't make the refund (#{e.message})".first(250))
      nil
    end

    def record(found)
      return unless found

      @refund.update!(status: found.status, airwallex_id: found.id, airwallex_status: found.state,
                      failure_reason: (found.failure_reason || "Airwallex gave no reason" if found.status == "failed"))
    end
  end
end
