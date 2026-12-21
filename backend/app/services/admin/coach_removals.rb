module Admin
  # HiCoach removes a coach (spec, "A coach who leaves"): the account is switched off, with all that
  # does (AccountSwitches.off: every sign-in ends, upcoming lessons, weekly lessons and group classes
  # are cancelled free and the students told), and the students get back what their unused package
  # credit is worth (Packages::PayBack). Only staff named to approve payouts, because money moves,
  # and with a typed reason. A coach whose account is already switched off can be removed too.
  #
  # The coach is told nothing by HiCoach's systems: staff tell them. Switching the account on again
  # (AccountSwitches.on) brings the coach back; what was paid back stays paid back, and what came off
  # the wallet stays off it.
  module CoachRemovals
    # What removing the coach now would do to money, for staff before they confirm: each batch of
    # unused credit and what goes back for it (Packages::PayBack::Row), the credit that is not paid
    # back, what comes off the wallet, and how much of that the wallet doesn't have, which HiCoach
    # pays and the coach then owes.
    Plan = Data.define(:rows, :left_out, :wallet_cents, :short_cents) do
      def cents = rows.sum(&:cents)
      def payers = rows.map(&:payer).uniq.size
    end

    def self.plan(coach, now:)
      rows = Packages::PayBack.preview(coach, now: now)
      wallet = rows.sum(&:wallet_cents)
      # Withdrawals not yet sent are still HiCoach's to take from (Payments::Chargeback.recover).
      has = Coach::Wallet.available_cents(coach, now) + coach.withdrawals.to_send.sum(:amount_cents)
      Plan.new(rows: rows, left_out: Packages::PayBack.left_out(coach, now: now), wallet_cents: wallet,
               short_cents: [ wallet - [ has, 0 ].max, 0 ].max)
    end

    def self.remove(coach, reason:, by:, now:)
      user = coach.user
      reason = reason.to_s.strip
      raise Refused, "Only staff named to approve payouts can remove a coach." unless StaffMember.approves_payouts?(by)
      raise Refused, "You can't remove your own account." if user.id == by.id
      raise Refused, "#{user.name} is already removed." if coach.removed_at
      # A coach can only close with no credit outstanding, so there is nothing to pay back.
      raise Refused, "#{user.name} closed this account, so there is nobody to remove." if Identity::Access.closed?(user)
      raise Refused, "Write why #{user.name} is removed." if reason.empty?
      raise Refused, "Keep the reason under #{AccountSwitch::NOTE_MAX} characters." if reason.length > AccountSwitch::NOTE_MAX

      AccountSwitches.off(user, reason: reason, by: by, now: now) unless Identity::Access.refused?(user)
      coach.with_lock do
        raise Refused, "#{user.name} is already removed." if coach.removed_at

        coach.update_columns(removed_at: now, updated_at: now)
        AccountSwitch.create!(user: user, staff: by, action: "removed", note: reason, created_at: now)
      end
      Packages::PayBack.call(coach, now: now)
    end
  end
end
