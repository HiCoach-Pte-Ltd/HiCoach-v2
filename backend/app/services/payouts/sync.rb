module Payouts
  # Asks Airwallex where a payout's transfer stands and records it (Payouts::Outcome). Airwallex's
  # messages only say which transfer to look at, so one that comes twice, late or out of order does
  # no harm. A payout Airwallex has no transfer for yet is left as it is.
  class Sync
    def initialize(payout, now:)
      @payout = payout
      @now = now
    end

    def call
      gateway = Payments.gateway
      transfer = @payout.airwallex_id ? gateway.payout(@payout.airwallex_id) : gateway.find_payout(@payout.request_id)
      transfer ? Outcome.new(@payout, now: @now).from(transfer) : @payout
    end
  end
end
