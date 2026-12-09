module Payouts
  # Asks Airwallex to make a payout's transfer. Airwallex is first asked whether it already has one
  # for this payout's request_id (an earlier try whose answer was lost), so a payout is never sent
  # twice. Raises Payments::Unavailable when Airwallex can't be reached: the payout stays as it is
  # and PayoutsJob tries again.
  class Send
    def initialize(payout, now:)
      @payout = payout
      @now = now
    end

    def call
      return @payout unless @payout.status == "starting"

      gateway = Payments.gateway
      transfer = gateway.find_payout(@payout.request_id) || create(gateway)
      transfer ? Outcome.new(@payout, now: @now).from(transfer) : @payout
    end

    private

    # The Transfer; nil once the payout has been recorded as refused.
    def create(gateway)
      gateway.send_payout(recipient_id: @payout.recipient_id, amount_cents: @payout.amount_cents,
                          request_id: @payout.request_id, reference: REFERENCE)
    rescue Payments::PayoutRefused => e
      # A refusal can also mean another try got there first.
      made = gateway.find_payout(@payout.request_id)
      return made if made

      Rails.logger.warn("Payout #{@payout.id} refused: #{e.message}")
      Outcome.new(@payout, now: @now).refused("Airwallex wouldn't make the transfer (#{e.message})")
      nil
    end
  end
end
