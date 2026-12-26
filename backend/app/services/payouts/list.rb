module Payouts
  # The Payouts page of the admin panel: the withdrawals to send now, those with Airwallex, those
  # for a later Sunday, and what Airwallex's balance is beside the list's total.
  class List
    # Of the payouts that are over: the last few, or enough for a whole Sunday.
    FINISHED_SHOWN = 30
    FINISHED_MOST = 300

    # problem: why this one isn't sent with the list ("On hold", "Waits", "No bank account"), or nil. waits_for: what a
    # removed coach's payout waits for (Coach::RemovedPayout), or one that has just failed (Payout#waits_until), or one to a
    # bank account that was just changed (CoachBankAccount#waits?), or nil. id_waits: whether it is a first payout that waits
    # for the ID (IdFirst), which can be so beside any of those.
    Row = Data.define(:withdrawal, :bank_account, :problem, :waits_for, :id_waits) do
      def ready? = problem.nil?
    end

    def initialize(now:)
      @now = now.in_time_zone
    end

    # How many withdrawals are waiting to be sent today, without those that wait for the coach's ID (IdFirst).
    def self.due_count(now)
      Withdrawal.to_send.where(paid_on: ..now.in_time_zone.to_date).where.not(coach_profile_id: IdFirst.coaches.select(:id)).count
    end

    # Those and the ones sent twice that nobody has dealt with, for the link in the bar.
    def self.waiting_count(now) = due_count(now) + sent_twice.count

    # Withdrawals with more than one payout that hasn't failed: one called failed was made after all (Outcome), and
    # another had been sent for it. Each matches its own transfer at Airwallex, so nothing else tells staff. Not once staff
    # have dealt with it.
    def self.sent_twice
      Withdrawal.where(extra_dealt_at: nil)
                .where(id: Payout.where.not(status: "failed").group(:withdrawal_id).having("COUNT(*) > 1").select(:withdrawal_id))
    end

    # Staff have dealt with one that arrived twice: it leaves the page and the number.
    def self.deal_with_twice(withdrawal, by:, now:)
      withdrawal.with_lock do
        raise Admin::Refused, "Both payouts haven't arrived yet, so there is nothing to deal with." unless withdrawal.extra_cents.positive?

        withdrawal.update!(extra_dealt_by: by, extra_dealt_at: now) unless withdrawal.extra_dealt_at
      end
    end

    def today = @now.to_date

    # Withdrawals whose Sunday has come and that aren't with Airwallex: never sent, or sent and failed.
    def due = @due ||= rows(Withdrawal.to_send.where(paid_on: ..today))

    # Those approving the list sends.
    def ready = due.select(&:ready?)

    def total_cents = ready.sum { _1.withdrawal.amount_cents }

    # Asked for after Saturday midnight: for a later Sunday.
    def coming = @coming ||= rows(Withdrawal.where(status: "requested").where("paid_on > ?", today))

    def with_airwallex = Payout.open.includes(:staff, withdrawal: { coach_profile: :user }).order(:created_at)

    def sent_twice = self.class.sent_twice.includes(:payouts, coach_profile: :user).order(:requested_at)

    def finished(most: false)
      Payout.where(status: %w[paid failed]).includes(:staff, withdrawal: [ :payouts, { coach_profile: :user } ])
            .order(updated_at: :desc).limit(most ? FINISHED_MOST : FINISHED_SHOWN)
    end

    # What took all of a failed payout (Withdrawal, used_up): the wallet's rows below zero since the coach asked for it,
    # each with its amount and its title in the wallet. Empty for any other payout.
    def took(payout)
      withdrawal = payout.withdrawal
      return [] unless withdrawal.used_up? && withdrawal.latest_payout == payout

      wallet = Coach::Wallet.new(withdrawal.coach_profile, now: @now)
      withdrawal.coach_profile.coach_earnings.where(amount_cents: ...0, earned_at: withdrawal.requested_at..withdrawal.updated_at)
                .order(:earned_at, :id).map { [ -_1.amount_cents, wallet.title(_1), _1.card_dispute ] }
    end

    # What HiCoach's Airwallex account has available; nil where payments are off or Airwallex can't
    # be reached.
    def balance_cents
      return @balance_cents if defined?(@balance_cents)

      @balance_cents = Payments.on? ? Payments.gateway.balance_cents : nil
    rescue Payments::Unavailable
      @balance_cents = nil
    end

    # The balance doesn't cover the list.
    def short? = !balance_cents.nil? && balance_cents < total_cents

    # Paying the list leaves less than the buffer.
    def low? = !balance_cents.nil? && !short? && ready.any? && balance_cents - total_cents < BUFFER_CENTS

    private

    def just_failed(payout)
      return unless (from = payout&.waits_until(@now))

      "Can be sent again from #{Copy.time(from)}. HiCoach first makes sure that Airwallex didn't make this payout after all."
    end

    def just_changed(account)
      return unless account&.waits?(@now)

      "Waits: new bank account, since #{Copy.day(account.changed_on)}. It can be sent from #{Copy.day(account.pays_from)}"
    end

    def rows(withdrawals)
      loaded = withdrawals.includes(:payouts, :held_by, coach_profile: %i[user bank_accounts]).to_a
      unchecked = IdFirst.coaches.where(id: loaded.map(&:coach_profile_id)).ids.to_set
      loaded.sort_by { [ _1.coach_profile.user.name.downcase, _1.requested_at ] }.map do |withdrawal|
        account = withdrawal.coach_profile.bank_accounts.find { _1.replaced_at.nil? }
        waits_for = Coach::RemovedPayout.new(withdrawal.coach_profile, now: @now).waits_for || just_failed(withdrawal.latest_payout) ||
                    just_changed(account)
        id_waits = unchecked.include?(withdrawal.coach_profile_id)
        problem = if withdrawal.held? then "On hold"
        elsif waits_for || id_waits then "Waits"
        elsif account.nil? then "No bank account"
        end
        Row.new(withdrawal: withdrawal, bank_account: account, problem: problem, waits_for: waits_for, id_waits: id_waits)
      end
    end
  end
end
