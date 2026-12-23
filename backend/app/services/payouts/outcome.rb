module Payouts
  # Records what came of a payout, on it and on its withdrawal, and tells the coach when it is paid
  # or has failed.
  #
  # - Paid: the withdrawal is paid, on today's date.
  # - Failed: the withdrawal is failed. Its money stays out of the wallet; it shows on the admin
  #   page to send again, and goes with the next list otherwise (decided 9 Dec 2026). If a
  #   chargeback took the wallet below zero while the transfer was with Airwallex, it comes off
  #   this withdrawal now, as it would have off one not yet sent (Payments::Chargeback.recover).
  #
  # - Made after all, though it was called failed: what a payment that went back took off the withdrawal meanwhile goes
  #   back onto it, since the whole amount went out. The wallet goes below zero, as for a chargeback while a transfer is
  #   with Airwallex, and other withdrawals not yet sent make it up.
  #
  # "Not made" is written only while the payout is still "starting": a late one never overwrites a payout that
  # Airwallex has.
  #
  # A payout moves its withdrawal unless a later one is on its way or paid, so a late word about an old failed
  # transfer can't undo one sent since, and one that was made after all counts.
  class Outcome
    def initialize(payout, now:)
      @payout = payout
      @now = now.in_time_zone
    end

    # transfer: a Payments::Transfer, what Airwallex says.
    def from(transfer)
      status = transfer.status == "sending" ? "sent" : transfer.status
      reason = transfer.failure_reason || (transfer.state == "CANCELLED" ? "Cancelled at Airwallex" : "Airwallex gave no reason")
      record(status: status, airwallex_id: transfer.id, airwallex_status: transfer.state, reason: reason)
    end

    # Airwallex wouldn't make the transfer at all.
    def refused(reason)
      record(status: "failed", airwallex_id: @payout.airwallex_id, airwallex_status: nil, reason: reason, only_from: "starting")
    end

    # HiCoach stopped it before Airwallex had it: the withdrawal is asked for again, as if never approved, and the
    # coach isn't told that a payout failed.
    def not_sent(reason)
      record(status: "failed", airwallex_id: nil, airwallex_status: nil, reason: reason, withdrawal_status: "requested", only_from: "starting")
    end

    private

    def record(status:, airwallex_id:, airwallex_status:, reason:, withdrawal_status: status, only_from: nil)
      withdrawal = @payout.withdrawal
      CoachLock.with(withdrawal.coach_profile) do
        @payout.lock!
        was = @payout.status
        next if only_from && was != only_from

        @payout.update!(status: status, airwallex_id: airwallex_id, airwallex_status: airwallex_status,
                        failure_reason: (reason.to_s.first(200) if status == "failed"),
                        paid_at: (@payout.paid_at || @now if status == "paid"),
                        failed_at: (@payout.failed_at || @now if status == "failed"))
        # Staff may have sent another since, or all of its money went back: then this changes only the payout's own record.
        whole_again(withdrawal) if %w[sent paid].include?(status) && last_that_counts?(withdrawal)
        if !withdrawal.used_up? && last_that_counts?(withdrawal)
          follow(withdrawal, withdrawal_status)
          tell_coach(withdrawal, withdrawal_status) if was != status
        end
      end
      @payout
    end

    def last_that_counts?(withdrawal) = withdrawal.payouts.where(created_at: @payout.created_at..).where.not(id: @payout.id).all?(&:failed?)

    def whole_again(withdrawal)
      taken = @payout.amount_cents - withdrawal.amount_cents
      return unless taken.positive?

      withdrawal.update!(status: "sending", amount_cents: @payout.amount_cents, reduced_cents: [ withdrawal.reduced_cents - taken, 0 ].max)
      Payments::Chargeback.recover(withdrawal.coach_profile, @now)
    end

    def follow(withdrawal, status)
      case status
      # The day it was first said to be paid: it is asked about for 3 days after (PayoutsJob).
      when "paid" then withdrawal.update!(status: "paid", paid_on: @payout.paid_at.in_time_zone.to_date)
      when "failed", "requested"
        withdrawal.update!(status: status)
        Payments::Chargeback.recover(withdrawal.coach_profile, @now)
      else withdrawal.update!(status: "sending")
      end
    end

    def tell_coach(withdrawal, status)
      return unless %w[paid failed].include?(status)

      data = { amount_cents: @payout.amount_cents, bank_account: @payout.bank_line }
      # What a payment that went back took off a failed one before it is sent again (recover, in follow): all of it
      # when nothing is left.
      less = status == "failed" ? @payout.amount_cents - withdrawal.reload.amount_cents : 0
      data.merge!(less_cents: less, less_for: withdrawal.reduced_for, covers: withdrawal.reduced_for(went_back: "a payment that went back to a student")) if less.positive?
      Notify.record(user: withdrawal.coach_profile.user, kind: "payout_#{status}", data: data)
    end
  end
end
