module Admin
  # HiCoach removes a coach (spec, "A coach who leaves"): the account is switched off, with all that
  # does (AccountSwitches.off: every sign-in ends, upcoming lessons, weekly lessons and group classes
  # are cancelled free and the students told), and the students get back what their unused package
  # credit is worth (Packages::PayBack). Only staff named to approve payouts, because money moves,
  # and with a typed reason. A coach whose account is already switched off can be removed too.
  #
  # A coach who closed their own account (Coach::CloseAccount) had no credit outstanding then, so as
  # a rule there is nobody to remove. Credit can still reach a student after closing (a package paid
  # for as the coach closed, whose answer from Airwallex came late; credit given back when HiCoach
  # decides a disagreement), and then removing is how the student is paid back: the account stays
  # closed, and only the paying back is done.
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

      # "2 students have unused credit that isn't paid back.", or nil.
      def left_line
        count = left_out.map { |batch, _| batch.payer_id }.uniq.size
        "#{count == 1 ? '1 student has' : "#{count} students have"} unused credit that isn't paid back." if count.positive?
      end
    end

    def self.plan(coach, now:)
      rows = Packages::PayBack.preview(coach, now: now)
      wallet = rows.sum(&:wallet_cents)
      # Withdrawals not yet sent are still HiCoach's to take from (Payments::Chargeback.recover).
      has = Coach::Wallet.available_cents(coach, now) + coach.withdrawals.to_send.sum(:amount_cents)
      Plan.new(rows: rows, left_out: Packages::PayBack.left_out(coach, now: now), wallet_cents: wallet,
               short_cents: [ wallet - [ has, 0 ].max, 0 ].max)
    end

    # Of these PayBack::Rows, the PayNow money Airwallex will most likely refuse to send back; nil when there is none.
    # It is still asked, so staff wait for its answer: whoever paid the student at once could have paid twice.
    def self.too_late_line(rows)
      cents = rows.select(&:too_late?).sum(&:cents)
      "#{Copy.money(cents)} of it was paid by PayNow more than 90 days ago. Airwallex doesn't send that back as a rule, so it will most likely have to go " \
        "another way. HiCoach asks Airwallex first: wait until this page says that it was refused." if cents.positive?
    end

    # The same for one refund (CardRefund), once Airwallex has said no and it isn't settled yet. Not while Airwallex may
    # still have made it, nor when some of it was given back there: the student could get it twice.
    def self.too_late_note(refund, now:)
      return unless refund.package_purchase&.too_late_for_paynow_back? && refund.refused? && !refund.settled_by_hand?

      from = Payments::SendRefund.settle_from(refund, now: now)
      "Airwallex refused this: #{Copy.first_name(refund.paid.payer.name)} paid by PayNow more than 90 days ago. HiCoach still has to send the " \
        "#{Copy.money(refund.amount_cents)} another way#{", but not before #{Copy.time(from)}: until then it may still have gone through" if from}. " \
        "Then mark it settled by hand on Disagreements."
    end

    # A coach who closed their own account and has no student with unused credit: nothing for
    # removing to do. Credit a student gave up by closing their own account waits for nobody, as when the coach
    # closes (Coach::CloseAccount#owed_back). The coach's page shows no "Remove this coach" card then, and remove refuses.
    def self.nobody_to_remove?(coach, now:)
      return false unless Identity::Access.closed?(coach.user) && coach.removed_at.nil?

      Packages::PayBack.preview(coach, now: now).all? { _1.batch.given_up_at } && Packages::PayBack.left_out(coach, now: now).empty?
    end

    # cents: what the page said goes back to students, so more or less isn't sent unseen.
    def self.remove(coach, reason:, by:, now:, cents: nil)
      user = coach.user
      reason = reason.to_s.strip
      raise Refused, "Only staff named to approve payouts can remove a coach." unless StaffMember.approves_payouts?(by)
      raise Refused, "You can't remove your own account." if user.id == by.id
      raise Refused, "#{user.name} is already removed." if coach.removed_at
      raise Refused, "#{user.name}'s account is closed and no student has unused credit, so there is nobody to remove." if nobody_to_remove?(coach, now: now)
      raise Refused.new("Write why #{user.name} is removed.", field: :reason) if reason.empty?
      raise Refused.new("Keep the reason under #{AccountSwitch::NOTE_MAX} characters.", field: :reason) if reason.length > AccountSwitch::NOTE_MAX

      if cents && (due = plan(coach, now: now).cents) != cents.to_i
        raise Refused, "What goes back to students changed while the page was open: it is #{Copy.money(due)} now. Nothing was done. Check it below, then press again."
      end

      # Marked as removed before the lessons are cancelled: the hourly job (Packages::Earn.expired) could run in between, and
      # would pay the coach for credit that goes back to the student.
      if Identity::Access.refused?(user) then mark(coach, reason: reason, by: by, now: now)
      else AccountSwitches.off(user, reason: reason, by: by, now: now) { mark(coach, reason: reason, by: by, now: now) }
      end
      ::Coach::IdPictures.leave(coach, now: now)
      Packages::PayBack.call(coach, now: now)
    end

    def self.mark(coach, reason:, by:, now:)
      user = coach.user
      # The account's row first, as switching it on takes the two (AccountSwitches.on), or two staff could wait for each other.
      user.with_lock("FOR NO KEY UPDATE") do
        raise Refused, "#{user.name}'s account was switched on again just now, so nothing is removed or paid back. Look again." unless Identity::Access.refused?(user)

        coach.lock!
        raise Refused, "#{user.name} is already removed." if coach.removed_at

        coach.update_columns(removed_at: now, updated_at: now)
        AccountSwitch.create!(user: user, staff: by, action: "removed", note: reason, created_at: now)
      end
    end
    private_class_method :mark
  end
end
