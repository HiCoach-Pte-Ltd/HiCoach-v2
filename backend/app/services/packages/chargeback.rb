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
  #   for it: an UnpaidCharge of the purchase, so they can't book until it is paid. Credit used after
  #   one was paid is owed as one more.
  #
  # When the dispute is won or dropped, exactly what it took goes back (the dispute keeps how much):
  # the credit, with the last day it always had, and the coach's money. What the student still owed for
  # the used credit is no longer owed; what they paid stays paid. If the bank then takes it further, it
  # is all taken again.
  #
  # A purchase can have more than one dispute. They are settled together, so the purchase's credit and
  # what is owed follow whichever of them has the money, in any order their messages arrive.
  #
  # The cautious choices, where the decision says nothing (docs/requirements.md, "Chargebacks", Built
  # 22 Dec 2026):
  #
  # - Credit a booked lesson holds stays with that lesson, and the lesson is not touched. When it ends
  #   the credit is used, so it is owed like the rest; when it is cancelled free the credit comes back
  #   and is taken at once (follow, from Credits::Settle).
  # - Credit past its last day is the coach's, as always (Earn.expired): nothing is paid back for it and
  #   the student isn't asked for it.
  # - A dispute of only part of the payment takes nothing: staff settle it by hand. Once the parts the bank has make up the
  #   whole payment they count together, as if it had been taken at once (M221): the first of them holds what is taken, and
  #   it all goes back when one part does. Airwallex doesn't say whether a dispute keeps its number when the bank takes it
  #   further, so two of the same amount can be the same money: then nothing is taken, and staff look (whole?, note).
  # - Money already refunded to the card (PayBack, a removed coach) is in nothing here: staff are told
  #   on the Disputes page (note) and settle it by hand.
  # - The package doesn't renew while the bank has its money (Renew).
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
      used = batch.credit_uses.select { _1.status == "used" }.sum(&:minutes) + Kept.used_minutes(batch.package_purchase)
      Split.new(unused_minutes: unused, back_cents: unused.zero? ? 0 : PayBack.worth(batch, unused),
                used_minutes: used, owed_cents: kept_cents(batch.package_purchase, used))
    end

    # What the coach keeps for the credit lessons used. "Paid per lesson": what the wallet received
    # for it, and for an hour it received as expired before a lesson used it after all (Earn.paid_as_expired) that hour's
    # value. "Paid upfront": its hours at the hour's value, or all of the coach's money when every
    # hour was used.
    def self.kept_cents(purchase, used_minutes)
      unless purchase.upfront?
        paid = purchase.coach_earnings.where(source: "package_credit_used").group(:lesson_id).sum(:amount_cents)
        used = CreditUse.where(status: "used").joins(:credit_batch).where(credit_batches: { package_purchase_id: purchase.id })
        return used.sum { [ paid[_1.lesson_id].to_i, purchase.hour_cents * _1.minutes / 60 ].max } +
               purchase.hour_cents * Kept.used_minutes(purchase) / 60
      end

      used_minutes >= purchase.minutes ? purchase.coach_cents : purchase.hour_cents * used_minutes / 60
    end

    # A purchase has two amounts. They are the same for a package, and can differ for money taken early that became credit:
    # - what the card paid (paid_cents), S$90 with a S$10 distance charge in it. The bank's disputes are parts of this, so
    #   they are added up and compared with this one only.
    # - what the credit was worth (charged_cents), S$80. Only this is the coach's and the student's to give back. One dispute
    #   of at least this much takes the credit, as it is all of the credit's money.
    def self.paid_cents(purchase) = (purchase.card_payment || purchase).charged_cents

    # Whether these disputes are of the whole payment, alone or together. Part of one is left to staff.
    # Together only when parts of different amounts make up what the card paid to the cent: the bank can't take more than
    # was paid, so a sum above it means that some of it is counted twice.
    def self.whole?(purchase, disputes)
      disputes.any? { _1.amount_cents >= purchase.charged_cents } || bank_cents(purchase, disputes) == paid_cents(purchase)
    end

    # Whether these disputes come to what the card paid or more, but may be the same money under two numbers.
    def self.maybe_twice?(purchase, disputes) = !whole?(purchase, disputes) && disputes.sum(&:amount_cents) >= paid_cents(purchase)

    # What the bank has of the payment, as far as is known: never more than the card paid. All of it when parts of different
    # amounts make it up. Else the largest sum of parts below it, so one more dispute never makes this less.
    def self.bank_cents(purchase, disputes)
      paid = paid_cents(purchase)
      amounts = disputes.map(&:amount_cents)
      sums(amounts.uniq).include?(paid) ? paid : sums(amounts).select { _1 < paid }.max
    end

    # Every sum that some of these amounts can make, 0 too.
    def self.sums(amounts) = amounts.inject([ 0 ]) { |found, cents| (found + found.map { _1 + cents }).uniq }
    private_class_method :sums

    # Whether the package's credit and money are taken for this dispute now: it has the money, and with the others that have
    # it that is the whole payment.
    def self.taking?(dispute)
      purchase = dispute.package_purchase
      dispute.money_taken? && whole?(purchase, purchase.card_disputes.select(&:money_taken?))
    end

    # The dispute that holds what was taken, while the coach can still get it back: the bank hasn't ruled for good on the whole
    # payment. Nil when there is none.
    def self.may_come_back(purchase)
      disputes = CardDispute.where(package_purchase: purchase).order(:opened_at, :id).to_a
      disputes.find(&:off_coach?) unless lost_for_good?(purchase, disputes)
    end

    # Whether the disputes the bank has ruled on make up the whole payment by themselves, whatever is still open beside them.
    def self.lost_for_good?(purchase, disputes) = whole?(purchase, disputes.select { _1.over? && _1.money_taken? })

    # Makes the purchase's credit, the coach's wallet and what the student owes match its disputes.
    # Safe to run again, at any time: it takes or gives back only the difference, and tells people
    # only of what changed.
    def self.settle(purchase, now:)
      CoachLock.with(purchase.coach_profile) do
        batch = CreditBatch.lock.find_by(package_purchase_id: purchase.id)
        next unless batch

        purchase.lock!
        # One record of the purchase for all that follows, read under its lock.
        batch.package_purchase = purchase
        # Those that give back go first, so a dispute that still has the money takes what another lets go.
        disputes = CardDispute.lock.where(package_purchase_id: purchase.id).order(:opened_at, :id).each { _1.package_purchase = purchase }
        taking = disputes.select(&:money_taken?)
        taking = [] unless whole?(purchase, taking)
        giving = disputes - taking
        minutes = cents = 0
        smaller = []
        (giving + taking).each do |dispute|
          minutes += taking.include?(dispute) ? take(dispute, purchase, batch, now) : -give_back(dispute, purchase, batch)
          cents += move_wallet(dispute, purchase, now, smaller)
        end
        kept = Kept.settle(purchase, taking: taking.any?, now: now)
        owed = taking.any? ? split(batch, now: now).owed_cents - never_sent_cents(purchase) : 0
        change, owing = owe(purchase, [ owed, 0 ].max)
        move_fee(purchase, taking.any?, now)
        tell_coach(purchase, minutes, cents, smaller)
        tell_payer(purchase, taking.any?, minutes + kept, change, owing)
      end
    end

    # Credit of these purchases was used or came free (Credits::Settle): a dispute that has their money
    # follows, so credit that comes free is taken before anyone can book with it.
    def self.follow(purchase_ids, now:)
      return if purchase_ids.empty?

      PackagePurchase.where(id: CardDispute.where(package_purchase_id: purchase_ids).select(:package_purchase_id))
                     .find_each { settle(_1, now: now) }
    end

    # What HiCoach gave back for a lesson that credit paid for (Disagreements::GiveBack) and that never reached the student:
    # the bank gave it to them instead, so they don't owe that credit. Of one settled by hand, what staff said HiCoach paid
    # did reach them.
    def self.never_sent_cents(purchase)
      purchase.card_refunds.reject { _1.disagreement_id.nil? || %w[sent done].include?(_1.status) }.sum { _1.amount_cents - _1.hicoach_paid_cents.to_i }
    end

    # What the coach is told when a dispute they read of while it was open is lost (Payments::Chargeback).
    def self.lost_data(dispute)
      purchase = dispute.package_purchase
      package_data(purchase).merge(payer_name: purchase.payer.name, minutes: dispute.credit_minutes, amount_cents: -dispute.coach_earnings.sum(:amount_cents))
    end

    # For HiCoach's staff, beside the disputed amount: what the dispute has done. Nil when nothing.
    def self.note(dispute)
      once = " once the dispute is over" unless dispute.over?
      purchase = dispute.package_purchase
      unless whole?(purchase, [ dispute ])
        unless taking?(dispute)
          having = purchase.card_disputes.select(&:money_taken?)
          # Paid while the disputes together had taken the whole payment.
          paid = owed_notes(dispute, purchase.unpaid_charges).compact
          return [ "part of the payment: nothing is taken, settle it by hand#{once}", *paid ].join("; ") unless dispute.money_taken? && maybe_twice?(purchase, having)

          return [ "the bank's disputes of this payment come to #{Copy.money(having.sum(&:amount_cents))}, and #{Copy.money(paid_cents(purchase))} was paid, " \
                 "so two of them may be the same money: nothing is taken. Look them up in Airwallex, then settle it by hand#{once}", *paid ].join("; ")
        end

        together = "counted with the bank's other disputes of this payment, which make up all of it"
      end
      taken = if dispute.credit_minutes.positive?
        "#{Copy.duration(dispute.credit_minutes)} of unused credit taken from the student, #{Copy.money(dispute.credit_cents)} " \
          "#{purchase.upfront? ? "off the coach's wallet" : 'the coach is not paid'}"
      end
      [ together, taken, *owed_notes(dispute, purchase.unpaid_charges), paid_twice_note(dispute, purchase), refunded_note(dispute, purchase),
        (Payments::Chargeback.not_sent_note(purchase.all_refunds.select { _1.status == "starting" }) if dispute.money_taken?),
        (Payments::Chargeback.by_hand_note(purchase.all_refunds.select(&:settled_by_hand?)) if dispute.money_taken?), Payments::Chargeback.cover_gone_note(dispute) ].compact.join("; ").presence
    end

    def self.owed_notes(dispute, charges)
      owing, paid = charges.partition { !_1.paid? }.map { |list| list.sum(&:amount_cents) }
      by_hand = " while the bank had the money: look at it by hand" unless taking?(dispute)
      [ ("the student owes #{Copy.money(owing)} for the credit used" if owing.positive?),
        ("the student paid #{Copy.money(paid)} for the credit used#{by_hand}" if paid.positive?) ]
    end

    # The student paid for the credit used, and then Airwallex said that what HiCoach had given back for it never arrived.
    def self.paid_twice_note(dispute, purchase)
      return unless dispute.money_taken? && purchase.unpaid_charges.any?(&:paid?)

      # Settled by hand, only what HiCoach didn't pay.
      cents = purchase.card_refunds.select { _1.disagreement_id && _1.failed? }
                      .sum { _1.amount_cents - (_1.hicoach_paid_cents || (_1.settled_by_hand? ? _1.amount_cents : 0)) }
      "#{Copy.money(cents)} given back for a lesson didn't go through, so that part wasn't owed: settle it by hand" if cents.positive?
    end

    # Money that went back to the card before the bank took the whole payment (PayBack, a removed
    # coach): the student has it twice, and it is in nothing this settles. Not what went back for a lesson HiCoach decided
    # on (Disagreements::GiveBack): that credit counts as used, so the student owes it again once it was sent.
    def self.refunded_note(dispute, purchase)
      refunded = purchase.all_refunds.reject { _1.failed? || _1.disagreement_id || _1.status == "starting" }.sum(&:amount_cents)
      return unless dispute.money_taken? && refunded.positive?

      "#{Copy.money(refunded)} of this payment was already refunded to the card: it is not in what the student owes, settle it by hand"
    end

    # Takes the unused credit. Returns the minutes taken now.
    def self.take(dispute, purchase, batch, now)
      parts = split(batch, now: now)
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
    # package now. Returns the cents that moved: below zero when they came off. smaller: gets the withdrawals that made smaller.
    def self.move_wallet(dispute, purchase, now, smaller)
      change = -(purchase.upfront? ? dispute.credit_cents : 0) - dispute.coach_earnings.sum(:amount_cents)
      return 0 if change.zero?

      CoachEarning.create!(coach_profile: purchase.coach_profile, package_purchase: purchase, card_dispute: dispute, earned_at: now,
                           source: change.negative? ? "chargeback" : "chargeback_returned", amount_cents: change)
      smaller.concat(Payments::Chargeback.recover(purchase.coach_profile, now)) if change.negative?
      change
    end

    # Makes the fee the coach's yearly statement shows match (M237): while the bank has the whole payment HiCoach keeps none.
    def self.move_fee(purchase, taking, now)
      change = (taking ? -purchase.fee_so_far_cents : 0) - purchase.fee_changes.sum(:amount_cents)
      purchase.fee_changes.create!(amount_cents: change, changed_at: now) unless change.zero?
    end

    # Makes what the student owes for the used credit match: cents in all while the bank has the
    # money, nothing once it is back. What they have paid stays paid and counts towards it, so only
    # the rest is owing, in one charge. Returns [ the change in what is owing, what is owing now ].
    def self.owe(purchase, cents)
      paid, open = UnpaidCharge.lock.where(package_purchase_id: purchase.id).partition(&:paid?)
      charge = open.first
      before = charge&.amount_cents.to_i
      owing = [ cents - paid.sum(&:amount_cents), 0 ].max
      if owing.zero? then charge&.destroy!
      elsif charge then charge.update!(amount_cents: owing)
      else UnpaidCharge.create!(package_purchase: purchase, payer: purchase.payer, amount_cents: owing, reason: UnpaidCharge::PACKAGE_DISPUTED)
      end
      [ owing - before, owing ]
    end

    # The coach is told each time credit of theirs is taken or comes back, with the money that moved.
    # smaller: the withdrawals it made smaller.
    def self.tell_coach(purchase, minutes, cents, smaller)
      return if minutes.zero?

      Notify.record(user: purchase.coach_profile.user, kind: minutes.positive? ? "package_charge_disputed" : "package_dispute_returned",
                    data: package_data(purchase).merge({ payer_name: purchase.payer.name, minutes: minutes.abs, amount_cents: cents.abs, withdrawals: smaller.presence,
                                                        over: lost_for_good?(purchase, purchase.card_disputes.reload) }.compact))
    end

    # The payer is told when credit is taken or comes back, and each time what they owe changes: with
    # what they owe now while the bank has the money, and with what they no longer owe once it is back.
    # Not while their own account is switched off.
    def self.tell_payer(purchase, taking, minutes, change, owing)
      credit = [ taking ? minutes : -minutes, 0 ].max
      return if credit.zero? && change.zero?
      return if Identity::Access.refused?(purchase.payer)

      Notify.record(user: purchase.payer, kind: taking ? "package_payment_taken_back" : "package_payment_given_back",
                    data: package_data(purchase).merge(coach_name: purchase.coach_profile.user.name, minutes: credit,
                                                       owed_cents: taking ? owing : -change))
    end

    def self.package_data(purchase)
      { purchase_id: purchase.id, hours: purchase.hours, credit_title: (purchase.title unless purchase.package?), sport_name: purchase.sport.name,
        price_cents: paid_cents(purchase) }.compact
    end
    private_class_method :never_sent_cents, :owed_notes, :paid_twice_note, :refunded_note, :take, :give_back, :move_wallet, :move_fee, :owe, :tell_coach, :tell_payer, :package_data
  end
end
