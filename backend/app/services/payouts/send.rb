module Payouts
  # Asks Airwallex to make a payout's transfer. Airwallex is first asked whether it already has one
  # for this payout's request_id (an earlier try whose answer was lost), so a payout is never sent
  # twice. Raises Payments::Unavailable when Airwallex can't be reached: the payout stays as it is
  # and PayoutsJob tries again.
  #
  # One Airwallex doesn't have yet, of a coach HiCoach has removed since it was approved, isn't made: it waits
  # as any payout of theirs does (Coach::RemovedPayout), and part of it may be a student's credit.
  class Send
    def initialize(payout, now:)
      @payout = payout
      @now = now
    end

    def call
      return @payout unless @payout.status == "starting"

      gateway = Payments.gateway
      transfer = gateway.find_payout(@payout.request_id)
      if transfer.nil? && Coach::RemovedPayout.new(@payout.withdrawal.coach_profile, now: @now).waits_for
        return Outcome.new(@payout, now: @now).not_sent("HiCoach removed the coach before this was sent")
      end

      transfer ||= create(gateway)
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
