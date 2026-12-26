module Payouts
  # Staff approve the Sunday list (decided 9 Dec 2026): every withdrawal on it that isn't held and
  # has a bank account gets a Payout, and each is then sent to Airwallex in the background
  # (SendPayoutJob). With only:, one withdrawal is sent: a failed one, sent again. Only staff named
  # to approve payouts on the staff list can do either (decided 9 Dec 2026).
  #
  # Nothing is sent when Airwallex's balance doesn't cover the total, or when the list is no longer
  # the one the staff member was looking at (count: and total_cents: are what their page showed; bank_account_id: is
  # the account named in the question before one is sent again).
  #
  # A new Payout has a new request_id, which Airwallex would pay as well. So Airwallex is first asked once more whether it
  # made an earlier one that failed without a word of a transfer (Payout#never_confirmed?); List keeps the withdrawal
  # back for the first half hour.
  class Approve
    CHANGED = "The list changed while you were looking at it. Check it and approve again.".freeze

    def initialize(staff:, now:, only: nil)
      @staff = staff
      @now = now
      @only = only
    end

    # The Payouts started. Raises Admin::Refused.
    # listed: the ids of the withdrawals the page listed, joined by commas: another one of the same amount isn't sent in
    # its place.
    def call(count: nil, total_cents: nil, bank_account_id: nil, listed: nil)
      unless StaffMember.approves_payouts?(@staff)
        raise Admin::Refused, "Only staff named to approve payouts can send them. The Staff page shows who they are."
      end
      raise Admin::Refused, "Payouts can't be sent here: this site has no Airwallex keys." unless Payments.on?

      rows = List.new(now: @now).ready
      rows = rows.select { _1.withdrawal.id == @only.id } if @only
      total = rows.sum { _1.withdrawal.amount_cents }
      raise Admin::Refused, @only ? CHANGED : "There is nothing to send." if rows.empty?
      if count && (rows.size != count.to_i || total != total_cents.to_i)
        raise Admin::Refused, CHANGED
      end
      raise Admin::Refused, CHANGED if listed && listed.split(",").sort != rows.map { _1.withdrawal.id }.sort

      check_earlier_ones!(rows.map(&:withdrawal))
      check_balance!(total)
      payouts = rows.filter_map { start(_1.withdrawal, bank_account_id) }
      raise Admin::Refused, CHANGED if payouts.empty?

      payouts.each { SendPayoutJob.perform_later(_1.id) }
      payouts
    end

    private

    def check_earlier_ones!(withdrawals)
      made = withdrawals.filter_map do |withdrawal|
        withdrawal.coach_profile.user.name if withdrawal.payouts.select(&:never_confirmed?).map { Sync.new(_1, now: @now).call }.any?(&:airwallex_id)
      end
      return if made.empty?

      raise Admin::Refused, "Nothing was sent: Airwallex already had a payout to #{made.to_sentence}. " \
                            "The page now shows where it stands. Check the list and approve again."
    rescue Payments::Unavailable
      raise Admin::Refused, "Airwallex couldn't be reached to check that a payout that failed wasn't made after all. " \
                            "Nothing was sent: try again in a minute."
    end

    def check_balance!(total)
      balance = Payments.gateway.balance_cents
      return if balance >= total

      raise Admin::Refused, "Airwallex has #{Copy.money(balance)} and this comes to #{Copy.money(total)}. Nothing was sent: " \
                            "top up the Airwallex account first."
    rescue Payments::Unavailable
      raise Admin::Refused, "Airwallex couldn't be reached to check the balance. Nothing was sent: try again in a minute."
    end

    # The Payout, or nil when the withdrawal can no longer be sent as approved (a chargeback used it up or made it
    # smaller, someone else approved it, also when that one has failed since, or the coach's bank account is gone, was just changed
    # (CoachBankAccount#waits?) or is another than the question named, or the ID check was taken away from a coach never paid).
    def start(listed, bank_account_id)
      # Read again: the coach may have been removed since the list was made.
      coach = CoachProfile.find(listed.coach_profile_id)
      CoachLock.with(coach) do
        withdrawal = Withdrawal.lock.find_by(id: listed.id)
        account = coach.bank_accounts.current.first
        next if withdrawal && withdrawal.amount_cents != listed.amount_cents
        next if withdrawal && withdrawal.latest_payout&.id != listed.latest_payout&.id
        next if bank_account_id && account&.id != bank_account_id
        next if account&.waits?(@now) || IdFirst.waits?(coach)
        next unless withdrawal&.to_send? && !withdrawal.held? && account && Coach::RemovedPayout.new(coach.reload, now: @now).waits_for.nil?

        withdrawal.update!(status: "sending")
        withdrawal.payouts.create!(staff: @staff, amount_cents: withdrawal.amount_cents, recipient_id: account.recipient_id,
                                   bank: account.bank, last4: account.last4, request_id: SecureRandom.uuid)
      end
    end
  end
end
