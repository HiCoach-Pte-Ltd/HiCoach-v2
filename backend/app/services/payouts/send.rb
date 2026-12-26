module Payouts
  # Asks Airwallex to make a payout's transfer. Airwallex is first asked whether it already has one
  # for this payout's request_id (an earlier try whose answer was lost), so a payout is never sent
  # twice. Raises Payments::Unavailable when Airwallex can't be reached, or says that the request_id was
  # used before though its list doesn't show the transfer yet: the payout stays as it is and PayoutsJob tries again.
  #
  # One try at a time: the payout's own job and PayoutsJob can come to it together, and PayoutsJob's list can be
  # minutes old. A try first writes when it began (sending_since), on a payout that is still to be sent and that no
  # other try has. No lock is held while Airwallex answers.
  #
  # One Airwallex doesn't have yet, of a coach HiCoach has removed since it was approved, isn't made: it waits
  # as any payout of theirs does (Coach::RemovedPayout), and part of it may be a student's credit. Nor is a first one whose
  # coach's ID check was taken away since (IdFirst).
  class Send
    # After this a try that never ended, because its server stopped, no longer keeps others off. It is longer than
    # a try can take: at most 4 questions to Airwallex, of 25 seconds each, or 50 for one Ruby asks a second time (a GET).
    TRY_ENDED_AFTER = 5.minutes

    def initialize(payout, now:)
      @payout = payout
      @now = now
    end

    def call
      return @payout unless begin_try

      send_once
    ensure
      Payout.where(id: @payout.id, sending_since: @began).update_all(sending_since: nil) if @began
    end

    private

    def begin_try
      # The clock, not @now: PayoutsJob has one @now for its whole list.
      began = Time.current.floor(6)
      mine = Payout.where(id: @payout.id, status: "starting").where("sending_since IS NULL OR sending_since < ?", began - TRY_ENDED_AFTER)
                   .update_all(sending_since: began)
      @began = began if mine == 1
      @payout.reload
      @began
    end

    def send_once
      gateway = Payments.gateway
      transfer = gateway.find_payout(@payout.request_id)
      if transfer.nil? && (reason = stopped)
        return Outcome.new(@payout, now: @now).not_sent(reason)
      end

      transfer ||= create(gateway)
      transfer ? Outcome.new(@payout, now: @now).from(transfer) : @payout
    end

    # Why it may not go any more, or nil.
    def stopped
      coach = @payout.withdrawal.coach_profile
      return "HiCoach removed the coach before this was sent" if Coach::RemovedPayout.new(coach, now: @now).waits_for

      "The coach's ID check was taken away before this was sent" if IdFirst.waits?(coach)
    end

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
    rescue Payments::Unavailable => e
      raise unless Payments.nothing_shown?(e, since: @payout.created_at)

      Outcome.new(@payout, now: @now).refused(Payments::NOTHING_SHOWN)
      nil
    end
  end
end
