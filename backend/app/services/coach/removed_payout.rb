module Coach
  # What is left in a removed coach's wallet is paid 14 days after the removal, once no student's dispute is open
  # (spec, "Small choices Joshua left to Claude", 18). A dispute is one with a student's bank (CardDispute) or a
  # disagreement HiCoach hasn't decided (Disagreement). It also waits while a student's unused credit is still to be
  # paid back (Packages::PayBack.sweep tries every minute): for "Paid upfront" credit that money is in this wallet.
  #
  # A payout the coach asked for before the removal waits the same way: Payouts::List, Payouts::Approve and
  # Payouts::Send ask waits_for. The coach can't sign in to ask for the rest, so sweep asks for it (Coach::Withdraw),
  # and staff approve it with the Sunday payouts like any other.
  #
  # A bank's enquiry Airwallex may never say the end of holds back only what was disputed, until staff end it
  # (Payments::Chargeback.end_enquiry!). The rest is paid.
  #
  # A coach who closed their own account is paid on the next Sunday, also when staff removed them later to pay a
  # student back (Coach::CloseAccount, Joshua, 21 Dec 2026).
  class RemovedPayout
    WAIT = 14.days

    def self.removed = CoachProfile.where.not(removed_at: nil).where.not(user_id: Identity::Access.closed.select(:id)).includes(:user)

    # Every hour (PackageCreditsJob). One coach's failure is reported and the next is still done.
    def self.sweep(now:)
      removed.find_each do |coach|
        new(coach, now: now).ask
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { removed_coach: "CoachProfile #{coach.id}" })
      end
    end

    # For staff, on the Payouts page: money that could be paid now but has nowhere to go.
    def self.for_staff(now:)
      removed.sort_by { _1.user.name.downcase }.reject { new(_1, now: now).waits_for }
             .flat_map { CloseAccount.new(_1, now: now).unpaid }
    end

    def initialize(coach_profile, now:)
      @coach = coach_profile
      @now = now.in_time_zone
    end

    # Why nothing is paid to this coach yet, in staff's words; nil when nothing holds it back, as for any coach who
    # isn't removed.
    def waits_for
      return if @coach.removed_at.nil? || Identity::Access.closed?(@coach.user)
      return "Waits until #{Copy.day_year(from.to_date)}, 14 days after the removal" if @now < from

      return "Waits until a student's dispute is settled" if dispute_open?
      return "Waits until the refund for a bank's enquiry is recorded on Disputes, or staff say there that none was made" if refund_awaited?

      return "Waits until a student's unused credit is paid back" if ::Packages::PayBack.preview(@coach, now: @now).any?

      "Waits: #{Copy.money(kept_cents)} stays in the wallet until a bank's enquiry is over (see Disputes)" if Wallet.available_cents(@coach, @now) < kept_cents
    end

    # What stays in the wallet for enquiries Airwallex may never say the end of: all that was disputed, the most the bank
    # can take.
    def kept_cents = @kept_cents ||= open_disputes.select(&:may_never_end?).sum(&:amount_cents)

    # What the wallet still holds for the coach, with payouts asked for and not sent.
    def left_cents = Wallet.available_cents(@coach, @now) + @coach.withdrawals.to_send.sum(:amount_cents)

    def from = @coach.removed_at.in_time_zone + WAIT

    def ask
      CoachLock.with(@coach) do
        @coach.reload
        # Switched on again meanwhile, or something holds it.
        next if @coach.removed_at.nil?

        ask_for_less if waits_for && kept_cents.positive?
        next if waits_for
        next if Wallet.bank_account_needed?(@coach) || Wallet.available_cents(@coach, @now) <= kept_cents

        Withdraw.new(@coach, now: @now, keep_cents: kept_cents).call
      end
    end

    private

    def dispute_open?
      Disagreement.undecided.joins(:lesson).exists?(lessons: { coach_profile_id: @coach.id }) ||
        open_disputes.any? { !_1.may_never_end? }
    end

    def open_disputes = @open_disputes ||= CardDispute.still_open.of_coach(@coach).reject { _1.nothing_bought? || _1.card_payment&.paid_for_nothing? }

    # A payout asked for before the removal takes what has to stay: it is asked for again without that.
    # shortcut: not one the bank turned away or staff hold back, which waits whole; do it when that happens.
    def ask_for_less
      return if @now < from || dispute_open? || Wallet.bank_account_needed?(@coach)

      asked = @coach.withdrawals.where(status: "requested", held_at: nil).where.missing(:payouts)
      return if Wallet.available_cents(@coach, @now) + asked.sum(:amount_cents) <= kept_cents

      asked.destroy_all
    end

    # It would come off this wallet, and nothing is left to take it from once the coach is paid.
    def refund_awaited? = CardDispute.where.not(card_payment_id: nil).of_coach(@coach).any?(&:refund_awaited?)
  end
end
