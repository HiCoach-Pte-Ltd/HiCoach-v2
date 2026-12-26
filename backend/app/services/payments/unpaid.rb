module Payments
  # A lesson that went ahead but whose card payment didn't go through at its end (spec, "A lesson
  # that is still unpaid", decided 9 Dec 2026). No lesson goes ahead without its money held, so
  # this is the last resort: a lesson that still got to its end with no hold (the holds check wasn't
  # running, or the hold was lost close to the lesson and the coach taught it: LostHold) and a card
  # that then said no. A late cancellation that is charged can be unpaid the same way.
  #
  # - HiCoach's staff see it in the admin panel (Unpaid).
  # - The payer is told (lesson_unpaid) and can't book again until it is paid. The coach is told too (lesson_not_paid_yet),
  #   and again once they are paid for it (lesson_paid_later).
  # - The coach's earning is recorded when the money arrives, not before (Payments::Charge).
  #
  # It is paid from "Your card": by Pay now, or by adding another card, which pays it at once. The
  # card is never tried again on its own. From the admin panel (decided 9 Dec 2026), staff named to
  # approve payouts can have HiCoach cover the coach, or mark it paid outside the app.
  module Unpaid
    APPROVERS_ONLY = "Only staff named to approve payouts can do this: it changes what a coach is paid.".freeze
    # Credit used from a package whose payment the student's bank took back (Packages::Chargeback): the
    # coach kept their pay for it, so there is nothing to cover and no cash for the coach to take.
    COACH_KEPT = "The coach kept their pay for this credit, so the money is HiCoach's: mark it paid to HiCoach once it is.".freeze
    # Records that the lesson's charge didn't go through; payment is the CardPayment that failed, or nil
    # when the payer has no card left to try. reason: given when no card was tried (SwitchedOff.cover).
    # Returns the UnpaidCharge, or nil when there is nothing to owe. Safe to call again.
    def self.record(lesson, payment, now:, reason: nil)
      cents = Lessons::Payment.new(lesson, now: now).card_cents
      return nil if cents.zero? || lesson.card_payments.exists?(status: "charged")

      reason ||= why_not(payment)
      charge = UnpaidCharge.create_with(payer: payment&.payer || lesson.payer, amount_cents: cents, reason: reason)
                           .find_or_create_by!(lesson: lesson)
      tell(charge) if charge.previously_new_record?
      charge
    end

    # What is still owed for a lesson once money taken early has paid its part (TakenEarly.pay_part): recorded, or brought
    # down when all of it was owed already. Call it inside CoachLock.
    def self.rest(lesson, payment, now:)
      charge = record(lesson, payment, now: now, reason: UnpaidCharge::MADE_LONGER) or return
      charge.with_lock do
        charge.update!(amount_cents: Lessons::Payment.new(lesson, now: now).card_cents, reason: UnpaidCharge::MADE_LONGER) unless charge.paid?
      end
    end

    # The same for a student's place in a group class that has ended. payment is nil when the payer
    # has no card left to try. Nil when the place's money has been taken (another run charged it meanwhile).
    def self.record_class(place, payment, now:, reason: nil)
      return nil if place.card_payments.exists?(status: "charged")

      reason ||= why_not(payment)
      charge = UnpaidCharge.create_with(payer: place.payer, amount_cents: GroupClasses::Price.place_cents(place), reason: reason)
                           .find_or_create_by!(group_class_place: place)
      tell(charge) if charge.previously_new_record?
      charge
    end

    # payment: the CardPayment that didn't go through, nil when there was no card to try.
    def self.why_not(payment)
      return UnpaidCharge::NO_CARD if payment.nil?

      payment.status == "needs_action" ? "needs_approval" : payment.failure_code.presence || "declined"
    end
    private_class_method :why_not

    # Tries every lesson this payer still owes again on the card they have now, oldest first.
    # Returns the UnpaidCharges tried; paid? says which went through. Raises Unavailable when
    # Airwallex can't be reached: what was paid before that stays paid.
    # shown_cents: what the page said is owed in all (Student::CardPage#shown_cents). When it isn't that any more, nil
    # and nothing is tried. Only the charges added up here are tried, and none of them grows, so a lesson that comes to
    # be owed a moment later waits for the next press. nil from an app build that doesn't send it: not compared.
    # shortcut: what is owed for a disputed package's used credit is never tried on a card (the same
    # login's bank has just taken a payment back); staff mark it paid. Charge it here if Joshua decides so.
    def self.pay(user, now:, shown_cents: nil)
      charges = UnpaidCharge.owing.for_card.where(payer: user).includes(:lesson, group_class_place: :group_class).order(:created_at).to_a
      return if charges.any? && shown_cents.present? && shown_cents.to_s != charges.sum(&:amount_cents).to_s

      charges.each { settle(_1, now: now) }
    end

    # Tries one unpaid lesson, or place in a class, again. Returns the UnpaidCharge.
    def self.settle(charge, now:)
      lesson = charge.subject
      # A payment still waiting from an earlier try belongs to the card of that time.
      lesson.card_payments.open.where.not(status: "held").find_each { ReleaseHold.new(_1, now: now, set_aside: true).call }
      use_money_taken(charge, now: now)
      payment = Charge.for(lesson, now: now).call
      if payment&.status == "charged" || lesson.card_payments.exists?(status: "charged")
        charge.update!(paid_at: now)
      elsif %w[failed needs_action].include?(payment&.status)
        # What this try's bank said, not the first one's: the payer is told why, and offered the approval.
        charge.update!(reason: why_not(payment))
      end
      charge
    end

    # Money Airwallex took too early for a place that was given up and taken again (CardPayment#left_to_staff!) pays what its
    # payer owes for that place, while it is still staff's to settle. So does what was to go back to their card and didn't
    # (StillHere). Raises Unavailable when Airwallex can't be asked.
    def self.use_money_taken(charge, now:)
      not_back = StillHere.payment(charge.subject)&.left_over_payment&.card_refund_id
      StillHere.use(charge.subject, now: now) if not_back && charge.subject.payer_id == charge.payer_id
      charge.subject.card_payments.where(status: "released", payer_id: charge.payer_id).joins(:left_over_payment)
            .merge(LeftOverPayment.open).find_each { Sync.new(_1, now: now).call }
    end

    # HiCoach pays the coach their usual earning now (its hold check failed, not the coach); the
    # payer still owes, and what they pay later is HiCoach's. Raises Admin::Refused. Refused too when the
    # money has been taken though this still reads as owing (paid_already).
    def self.cover(charge, by:, now:)
      approver!(by)
      raise Admin::Refused, COACH_KEPT if charge.for_package?

      paid = nil
      charge.with_lock do
        next if (paid = paid_already(charge, now))
        raise Admin::Refused, "HiCoach has covered that #{charge.noun} already." if charge.covered?

        charge.update!(covered_at: now, covered_by: by)
        Charge.earn(charge.subject, charge.amount_cents, now: now)
      end
      raise Admin::Refused, paid if paid

      charge
    end

    # Paid outside the app, to: "hicoach" (the coach earns as usual, unless HiCoach covered them
    # already) or "coach" (cash to the coach: no earning). The payer is told (tell_paid). A hold or bank approval still open for
    # the lesson is let go first, so the card isn't charged as well. Raises Admin::Refused, or
    # Unavailable when Airwallex can't be reached to let it go.
    def self.mark_paid(charge, to:, by:, now:)
      approver!(by)
      raise ArgumentError, "paid to #{to.inspect}" unless UnpaidCharge::PAID_TO.include?(to)
      return mark_package_paid(charge, to: to, by: by, now: now) if charge.for_package?

      lesson = charge.subject
      lesson.card_payments.open.find_each { ReleaseHold.new(_1, now: now, set_aside: true).call }
      use_money_taken(charge, now: now)
      paid = nil
      charge.with_lock do
        next if (paid = paid_already(charge, now))
        raise Admin::Refused, "A card payment for that #{charge.noun} is going through right now. Look again in a minute." if card_paying?(charge)
        if to == "coach" && charge.covered?
          raise Admin::Refused, "HiCoach has paid the coach for this #{charge.noun} already, so the money is HiCoach's: " \
                                "ask the coach to pass it on, then mark it paid to HiCoach."
        end

        charge.update!(paid_at: now, paid_to: to, marked_paid_by: by)
        Charge.earn(lesson, charge.amount_cents, now: now) if to == "hicoach" && !charge.covered?
        tell_paid(charge)
      end
      raise Admin::Refused, [ paid, (cash_back_line(charge) if to == "coach") ].compact.join(" ") if paid

      charge
    end

    # The card has paid what staff were told was paid in cash, so the student may have paid twice. Nil when no card paid it.
    def self.cash_back_line(charge)
      return unless charge.subject.card_payments.exists?(status: "charged")

      name = Copy.first_name(charge.payer.name)
      "#{Copy.money(charge.amount_cents)} from #{name}'s card pays for it. If the coach has the cash too, ask them to give it back to #{name}."
    end
    private_class_method :cash_back_line

    # What a student owes for a disputed package's used credit, paid to HiCoach outside the app. No card
    # pays it and the coach earns nothing more: they kept their pay for that credit.
    def self.mark_package_paid(charge, to:, by:, now:)
      raise Admin::Refused, COACH_KEPT if to == "coach"

      charge.with_lock do
        raise Admin::Refused, "That #{charge.noun} is paid already." if charge.paid?

        charge.update!(paid_at: now, paid_to: to, marked_paid_by: by)
        tell_paid(charge)
      end
      charge
    end
    private_class_method :mark_package_paid

    # Whether a card is paying for what is owed, or has paid: money held for it that a charge is about to
    # take (Charge), begun since the caller let the open payments go, or money taken. Read under the charge's
    # lock, past the query cache. Whoever would settle what is owed another way (credit, a disagreement, paid
    # outside the app) then leaves it to the card. Charge reads what is owed under the same lock once its hold
    # is on record and before it takes anything, so one of the two always sees the other.
    def self.card_paying?(charge) = CardPayment.uncached { charge.subject.card_payments.exists?(status: %w[held charged]) }

    # "That lesson is paid already." when it is, nil while it is owed. Called under the charge's lock. Money
    # the card paid whose mark was never made (rows from before the charge made it itself) is marked paid
    # here, so it leaves the unpaid list and its payer can book again; the caller refuses once the lock's
    # transaction has ended, so the mark is kept.
    def self.paid_already(charge, now)
      return unless charge.paid? || charge.subject.card_payments.exists?(status: "charged")

      charge.update!(paid_at: now) unless charge.paid?
      "That #{charge.noun} is paid already."
    end
    private_class_method :paid_already

    def self.approver!(staff)
      raise Admin::Refused, APPROVERS_ONLY unless StaffMember.approves_payouts?(staff)
    end

    def self.tell(charge)
      Rails.logger.error("Unpaid #{charge.noun} #{charge.subject.id}: #{charge.amount_cents} cents owed (#{charge.reason})")
      tell_payer(charge)
      tell_coach(charge)
    end
    private_class_method :tell

    def self.tell_payer(charge)
      # Nobody is told anything while their account is switched off: they see what they owe on "Your
      # card", and can't book, once it is on again.
      return if Identity::Access.refused_now?(charge.payer)

      data = { starts_at: charge.occasion.starts_at.in_time_zone.iso8601, ends_at: charge.occasion.ends_at.in_time_zone.iso8601,
               amount_cents: charge.amount_cents, coach_name: charge.occasion.coach_profile.user.name }
      if (place = charge.group_class_place)
        Notify.record(user: charge.payer, kind: "class_unpaid", data: GroupClasses.place_data(place).merge(data))
      else
        Notify.record(user: charge.payer, kind: "lesson_unpaid", lesson: charge.lesson, data: data)
      end
    end
    private_class_method :tell_payer

    # The coach's pay waits for the money. Not when HiCoach pays them at once (SwitchedOff.cover): they read only that
    # HiCoach has paid them (tell_coach_paid). In a savepoint of its
    # own: this runs where the lesson ends and what is owed is recorded, and a fault here undoes neither.
    def self.tell_coach(charge)
      return if charge.reason == SwitchedOff::REASON

      Notification.transaction(requires_new: true) { record_for_coach(charge, "lesson_not_paid_yet", no_card: (true if charge.reason == UnpaidCharge::NO_CARD)) }
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { coach_not_told_unpaid: "UnpaidCharge #{charge.id}" })
    end
    private_class_method :tell_coach

    # A coach who read that it isn't paid reads once that they are paid for it after all: the payer paid, by card, with
    # credit or to HiCoach, or HiCoach covered it. So does one HiCoach paid at once
    # (SwitchedOff.cover), who read nothing before. Not when they got it in cash, or HiCoach decided that it isn't owed.
    # Called after each change to what is owed (UnpaidCharge), whoever made it; a fault here never undoes a payment.
    def self.tell_coach_paid(charge)
      return if charge.for_package? || !(charge.paid? || charge.covered?) || [ "coach", UnpaidCharge::NOBODY ].include?(charge.paid_to)

      # Under the charge's lock, so that of two presses of Pay now in the same moment only one tells the coach.
      charge.with_lock do
        told = Notification.where(user: charge.coach_profile.user).where("data->>'charge_id' = ?", charge.id).pluck(:kind)
        at_once = charge.reason == SwitchedOff::REASON && !charge.paid?
        record_for_coach(charge, "lesson_paid_later", covered: !charge.paid?) if told == (at_once ? [] : %w[lesson_not_paid_yet])
      end
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { coach_not_told_paid: "UnpaidCharge #{charge.id}" })
    end

    def self.record_for_coach(charge, kind, **more)
      coach = charge.coach_profile.user
      return if Identity::Access.refused_now?(coach)

      title = charge.group_class_place && charge.occasion.shown_title
      Notify.record(user: coach, kind: kind, lesson: charge.lesson,
                    data: { charge_id: charge.id, starts_at: charge.occasion.starts_at.in_time_zone.iso8601, amount_cents: charge.amount_cents,
                            learner_name: charge.learner.name, payer_name: charge.payer.name, title: title, **more }.compact)
    end
    private_class_method :record_for_coach

    # Staff marked it paid: the payer is told, as they couldn't book until then. What else they owe is read when the
    # words are written (Push::Words::Money).
    def self.tell_paid(charge)
      return if Identity::Access.refused_now?(charge.payer)

      data = { amount_cents: charge.amount_cents, paid_to: charge.paid_to, noun: charge.noun, coach_name: charge.coach_profile.user.name }
      unless charge.for_package?
        data.merge!(starts_at: charge.occasion.starts_at.in_time_zone.iso8601, learner_name: charge.learner.name,
                    group_class_id: charge.group_class_place&.group_class_id)
      end
      Notify.record(user: charge.payer, kind: "owed_marked_paid", lesson: charge.lesson, data: data.compact)
    end
    private_class_method :tell_paid
  end
end
