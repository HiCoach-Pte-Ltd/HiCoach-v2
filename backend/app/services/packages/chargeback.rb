module Packages
  # A student disputed a package's payment with their bank (spec, "Chargebacks", Joshua, 21 Dec 2026:
  # "we will need to see how much of the credit is used, how much is left, and the credit that is left
  # will be the amount that the coach has to pay back if the bank rules against us", and "if the student
  # already used the credit then they should pay for it"). Payments::Chargeback records the dispute;
  # this makes the package's credit, the coach's wallet and what the student owes match it.
  #
  # While the bank has the money (CardDispute#money_taken?, as for a lesson):
  #
  # - The credit not yet used is taken from the student: it can't be booked with
  #   (CreditBatch#paid_back_minutes, as when a coach is removed).
  # - The coach pays back what that credit is worth to them, the package's price less HiCoach's fee
  #   divided by its hours, as PayBack values it. "Paid upfront": it comes off the wallet at once (a
  #   chargeback earning below zero; withdrawals not yet sent are made smaller first). "Paid per
  #   lesson": HiCoach still holds it, so nothing comes off the wallet and the coach is never paid for it.
  # - The credit already used stays paid to the coach, and the student owes HiCoach what the coach keeps
  #   for it: an UnpaidCharge of the purchase, so they can't book until it is paid.
  #
  # When the dispute is won or dropped, exactly what it took goes back (the dispute keeps how much):
  # the credit, with the last day it always had, and the coach's money. What the student still owed for
  # the used credit is no longer owed. If the bank then takes it further, it is all taken again.
  #
  # The cautious choices, where the decision says nothing (docs/requirements.md, "Chargebacks", Built
  # 22 Dec 2026):
  #
  # - Credit a booked lesson holds stays with that lesson, and the lesson is not touched. When it ends
  #   the credit is used, so it is owed like the rest; when it is cancelled free the credit comes back
  #   and is taken at once (follow, from Credits::Settle).
  # - Credit past its last day is the coach's, as always (Earn.expired): nothing is paid back for it and
  #   the student isn't asked for it.
  # - A dispute of only part of the payment takes nothing: staff settle it by hand.
  # - The package doesn't renew while the bank has its money (Renew).
  #
  # shortcut: one dispute for a purchase at a time. Two open at once would each be settled alone;
  # settle them together if Airwallex is ever seen to open a second.
  module Chargeback
    # unused_minutes of credit to take now, worth back_cents to the coach; used_minutes lessons have
    # used, for which the coach keeps owed_cents.
    Split = Data.define(:unused_minutes, :back_cents, :used_minutes, :owed_cents)

    # The one place a disputed package's credit is split and valued. One hour of credit is worth the
    # coach's share of it (PackagePurchase#hour_cents); the cents the rounding leaves go back with the
    # unused credit, and stay with the coach when every hour was used, as Earn and PayBack have them.
    # So what goes back and what the coach keeps always add up to what the coach received.
    def self.split(batch, now:)
      unused = batch.expires_on < Credits.today(now) ? 0 : batch.left_minutes
      used = batch.credit_uses.select { _1.status == "used" }.sum(&:minutes)
      Split.new(unused_minutes: unused, back_cents: unused.zero? ? 0 : PayBack.worth(batch, unused),
                used_minutes: used, owed_cents: kept_cents(batch.package_purchase, used))
    end

    # What the coach keeps for the credit lessons used. "Paid per lesson": what the wallet received
    # for it. "Paid upfront": its hours at the hour's value, or all of the coach's money when every
    # hour was used.
    def self.kept_cents(purchase, used_minutes)
      return purchase.coach_earnings.where(source: "package_credit_used").sum(:amount_cents) unless purchase.upfront?

      used_minutes >= purchase.minutes ? purchase.coach_cents : purchase.hour_cents * used_minutes / 60
    end

    # The whole payment is disputed. Part of one is left to staff.
    def self.whole?(dispute) = dispute.amount_cents >= dispute.package_purchase.charged_cents

    # Whether the package's credit and money are taken for this dispute now.
    def self.taking?(dispute) = dispute.money_taken? && whole?(dispute)

    # Makes the purchase's credit, the coach's wallet and what the student owes match the dispute.
    # Safe to run again, at any time: it takes or gives back only the difference.
    def self.settle(dispute, now:)
      purchase = dispute.package_purchase
      CoachLock.with(purchase.coach_profile) do
        batch = CreditBatch.lock.find_by(package_purchase_id: purchase.id)
        next unless batch

        purchase.lock!
        dispute.lock!
        # One record of the purchase for all that follows, read under its lock.
        batch.package_purchase = purchase
        parts = split(batch, now: now) if taking?(dispute)
        minutes = parts ? take(dispute, purchase, batch, parts, now) : -give_back(dispute, purchase, batch)
        cents = move_wallet(dispute, purchase, now)
        owed = owe(purchase, parts ? parts.owed_cents : 0)
        tell_coach(purchase, minutes, cents)
        tell_payer(purchase, minutes, owed)
      end
    end

    # Credit of these purchases was used or came free (Credits::Settle): a dispute that has their money
    # follows, so credit that comes free is taken before anyone can book with it.
    def self.follow(purchase_ids, now:)
      return if purchase_ids.empty?

      CardDispute.where(package_purchase_id: purchase_ids).find_each { settle(_1, now: now) }
    end

    # For HiCoach's staff, beside the disputed amount: what the dispute has done. Nil when nothing.
    def self.note(dispute)
      return "part of the payment: nothing is taken, settle it by hand" unless whole?(dispute)

      purchase = dispute.package_purchase
      taken = if dispute.credit_minutes.positive?
        "#{Copy.duration(dispute.credit_minutes)} of unused credit taken from the student, #{Copy.money(dispute.credit_cents)} " \
          "#{purchase.upfront? ? "off the coach's wallet" : 'the coach is not paid'}"
      end
      [ taken, owed_note(dispute, purchase.unpaid_charge) ].compact.join("; ").presence
    end

    def self.owed_note(dispute, charge)
      return unless charge

      owed = "#{Copy.money(charge.amount_cents)} for the credit used"
      if !charge.paid? then "the student owes #{owed}"
      elsif dispute.money_taken? then "the student paid #{owed}"
      else "the student paid #{owed} while the bank had the money: look at it by hand"
      end
    end

    # Takes the unused credit. Returns the minutes taken now.
    def self.take(dispute, purchase, batch, parts, now)
      minutes = parts.unused_minutes
      return 0 if minutes.zero?

      settled = purchase.settled_at || (now if PayBack.last?(batch, minutes))
      batch.update!(paid_back_minutes: batch.paid_back_minutes + minutes)
      purchase.update!(paid_back_cents: purchase.paid_back_cents + parts.back_cents, settled_at: settled)
      dispute.update!(credit_minutes: dispute.credit_minutes + minutes, credit_cents: dispute.credit_cents + parts.back_cents)
      minutes
    end

    # Gives back exactly what the dispute took. Returns the minutes given back now.
    def self.give_back(dispute, purchase, batch)
      minutes = dispute.credit_minutes
      return 0 if minutes.zero?

      batch.update!(paid_back_minutes: batch.paid_back_minutes - minutes)
      # A "Paid per lesson" package with credit to use again is no longer finished.
      purchase.update!(paid_back_cents: purchase.paid_back_cents - dispute.credit_cents,
                       settled_at: (purchase.settled_at if PayBack.last?(batch, 0)))
      dispute.update!(credit_minutes: 0, credit_cents: 0)
      # The credit is free again: the payer's booked lessons reserve it, as any credit that comes back.
      Credits::TopUp.soon(purchase)
      minutes
    end

    # Makes the wallet's entries for this dispute add up to what it takes from a "Paid upfront"
    # package now. Returns the cents that moved: below zero when they came off.
    def self.move_wallet(dispute, purchase, now)
      change = -(purchase.upfront? ? dispute.credit_cents : 0) - dispute.coach_earnings.sum(:amount_cents)
      return 0 if change.zero?

      CoachEarning.create!(coach_profile: purchase.coach_profile, package_purchase: purchase, card_dispute: dispute, earned_at: now,
                           source: change.negative? ? "chargeback" : "chargeback_returned", amount_cents: change)
      Payments::Chargeback.recover(purchase.coach_profile, now) if change.negative?
      change
    end

    # Makes what the student owes for the used credit match: cents while the bank has the money, nothing
    # once it is back. Returns the cents newly owed, minus the cents no longer owed, or 0. One that is
    # paid already is left as it is: staff read it on the Disputes page.
    def self.owe(purchase, cents)
      charge = UnpaidCharge.lock.find_by(package_purchase_id: purchase.id)
      if charge.nil?
        return 0 unless cents.positive?

        UnpaidCharge.create!(package_purchase: purchase, payer: purchase.payer, amount_cents: cents, reason: UnpaidCharge::PACKAGE_DISPUTED)
        cents
      elsif charge.paid? then 0
      elsif cents.zero?
        charge.destroy!
        -charge.amount_cents
      else
        charge.update!(amount_cents: cents)
        0
      end
    end

    # The coach is told each time credit of theirs is taken or comes back, with the money that moved.
    def self.tell_coach(purchase, minutes, cents)
      return if minutes.zero?

      Notify.record(user: purchase.coach_profile.user, kind: minutes.positive? ? "package_charge_disputed" : "package_dispute_returned",
                    data: package_data(purchase).merge(payer_name: purchase.payer.name, minutes: minutes.abs, amount_cents: cents.abs))
    end

    # The payer is told when credit is taken or comes back, and when they owe or no longer owe; not
    # while their own account is switched off.
    def self.tell_payer(purchase, minutes, owed)
      return if minutes.zero? && owed.zero?
      return if Identity::Access.refused?(purchase.payer)

      back = minutes.negative? || owed.negative?
      Notify.record(user: purchase.payer, kind: back ? "package_payment_given_back" : "package_payment_taken_back",
                    data: package_data(purchase).merge(coach_name: purchase.coach_profile.user.name, minutes: minutes.abs,
                                                       owed_cents: owed.abs))
    end

    def self.package_data(purchase)
      { purchase_id: purchase.id, hours: purchase.hours, sport_name: purchase.sport.name, price_cents: purchase.charged_cents }
    end
    private_class_method :owed_note, :take, :give_back, :move_wallet, :owe, :tell_coach, :tell_payer, :package_data
  end
end
