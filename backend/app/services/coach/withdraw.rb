module Coach
  # The coach withdraws from the wallet (spec, "Payouts and earnings"): everything available now, with
  # no minimum and no fee, to be paid on the Sunday after the coming Saturday midnight. Pending money
  # stays. The earnings the withdrawal covers are marked with it. Where payouts can be sent, the coach
  # needs a bank account first. keep_cents stays in the wallet (Coach::RemovedPayout).
  class Withdraw
    def initialize(coach_profile, now:, keep_cents: 0)
      @coach = coach_profile
      @now = now.in_time_zone
      @keep_cents = keep_cents
    end

    # Returns the Withdrawal. Raises ::Requests::Refused (bank_account_needed, nothing_to_withdraw).
    def call
      CoachLock.with(@coach) do
        raise ::Requests::Refused.new("bank_account_needed", Copy.refusal("bank_account_needed")) if Wallet.bank_account_needed?(@coach)

        amount = Wallet.available_cents(@coach, @now) - @keep_cents
        raise ::Requests::Refused.new("nothing_to_withdraw", nothing_left) unless amount.positive?

        covered = Wallet.available_earnings(@coach, @now).where(withdrawal_id: nil).pluck(:id)
        withdrawal = @coach.withdrawals.create!(amount_cents: amount, requested_at: @now, paid_on: Wallet.paid_on(@coach, @now))
        CoachEarning.where(id: covered).update_all(withdrawal_id: withdrawal.id)
        withdrawal
      end
    end

    private

    # Asked again after a lost answer, all of it is in the withdrawal already made: the wallet's own words for that one,
    # "S$304 is to be paid on Sun 13 Dec."
    def nothing_left
      Wallet.new(@coach, now: @now).on_the_way&.fetch(:line) || Copy.refusal("nothing_to_withdraw")
    end
  end
end
