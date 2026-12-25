module Payments
  # Takes the money for a lesson from the hold on the payer's card, and records what the coach
  # earned (spec, "Charging and credits", 6, and "What happens to the held amount"): at the lesson's
  # end, or for a cancellation that is charged (weather, or the student cancelling inside the
  # coach's window). The amount is the part credits don't cover. Airwallex never takes more than was held, so a hold
  # that is for less (the place changed once the lesson had started, say) is let go for one that covers it.
  #
  # The coach's earning is the charge less HiCoach's fee (Fees), recorded with the charge: a
  # lesson_charge, or a cancellation_charge for a cancelled lesson. It is pending in the wallet
  # until 48 hours after the lesson's end (Coach::Wallet).
  #
  # Every lesson that goes ahead has its hold (CardHoldsJob cancels one that doesn't, a day before),
  # so the charge can't be declined. Holding now is the last resort for a lesson that still reaches
  # its charge with none: the holds check wasn't running, or the lesson was booked before payments
  # were on and the payer has saved a card since.
  class Charge
    # How long after a late cancellation its missing charge is still made (cancellations_owed).
    LATE_CHARGE_FOR = 30.days

    # A cancelled lesson for which Lessons::Payment#card_cents is 0 because credit covers all of it: its
    # reserved credit is as long as the lesson, it has no distance charge that is due without a trip, and
    # it doesn't ask for a group class (credit doesn't pay for those).
    PAID_BY_CREDIT = <<~SQL.squish.freeze
      lessons.class_rates = '{}'
      AND lessons.reserved_credit_minutes * 60 >= EXTRACT(EPOCH FROM lessons.ends_at - lessons.starts_at)
      AND (NOT lessons.surcharge_when_no_trip OR lessons.surcharge_cents = 0)
    SQL

    # The charge for a lesson, or for a student's place in a group class.
    def self.for(subject, now:) = (subject.is_a?(GroupClassPlace) ? ClassCharge : self).new(subject, now: now)

    # Records the coach's earning for cents paid for a lesson or a place in a class: the cents less
    # HiCoach's fee, the lesson's or the class's own (HasFee) however long after booking the money comes.
    def self.earn(subject, cents, now:)
      what = if subject.is_a?(GroupClassPlace)
        { coach_profile: subject.group_class.coach_profile, group_class_place: subject, source: "class_charge" }
      else
        { coach_profile: subject.coach_profile, lesson: subject,
          source: subject.status == "cancelled" ? "cancellation_charge" : "lesson_charge" }
      end
      CoachEarning.create!(**what, earned_at: now, amount_cents: subject.fee.coach_receives_cents(cents))
    end

    class LessTaken < StandardError; end

    # Staff are told when less was taken than there was to pay and nobody is asked for the rest: a lesson made longer while
    # the bank's screen was open, which HiCoach had paid the coach for before the money came. Otherwise the rest is owed
    # (TakenEarly.pay_part).
    def self.tell_of_less(subject, taken_cents, due_cents)
      return if taken_cents >= due_cents

      what = "#{subject.is_a?(GroupClassPlace) ? "Class place" : "Lesson"} #{subject.id}"
      ActiveRecord.after_all_transactions_commit do
        Rails.error.report(LessTaken.new("#{what}: #{Copy.money(taken_cents)} was taken and #{Copy.money(due_cents)} was to be paid"), handled: true,
                           context: { what_it_means: "It counts as paid. The student isn't asked for the other #{Copy.money(due_cents - taken_cents)}, " \
                                                     "and the coach isn't paid for that part unless HiCoach had covered them. Decide by hand what to do about it" })
      end
    end

    # The cancelled lessons whose cancellation is charged and may still have money to take
    # (CardChargesJob charges them; SwitchedOff lists them for staff). Nothing is charged or recorded
    # as unpaid for them yet, and one of these is so:
    # - a hold or payment of theirs is open;
    # - a hold of theirs was let go at or after the cancellation: it turned out to be gone at
    #   Airwallex, and the fresh one was never finished or never begun;
    # - its payer once had a hold that was let go before it was cancelled, with no new one yet (an old hold
    #   being replaced, say), and it was cancelled in the last 30 days: nobody expects a charge months later;
    # - its payer had saved a card by the time it was cancelled and has one now, and it was cancelled in the last
    #   30 days: it was cancelled in the minutes after it was booked or moved closer, before the holds check ran.
    #   A card saved only later is not charged for it, nor are the cancellations moved from the old app. Nor is a week its
    #   payer was never asked to accept when the card they had was gone before they cancelled (WithoutCard.never_asked);
    # - the hold was lost close to the lesson's time (LostHold);
    # - it never had one, because it came from the old app 2 days or less before its start (CardGrace.paid_at_once);
    # - it needed none until staff made it longer than its credit (MadeLonger);
    # - the student cancelled it, or it was called off for weather, while staff had stopped the cards, with or without a card (WithoutCard.cancelled).
    # So a charge that was cut short is always taken up again. One recorded as unpaid is left out: its
    # card is never tried again by itself (Payments::Unpaid).
    # One that credit pays for in full is left out: a card pays nothing for it (PAID_BY_CREDIT). It is worked
    # out from the lesson each time, so one whose credit goes back is in the list again. Not left out while money taken
    # early waits for it: that was for the distance charge, which then goes back to the card (keep). Whoever asks whether
    # money is still to be taken asks still_to_charge.
    def self.cancellations_owed
      payments = CardPayment.for_lessons
      let_go = payments.where(status: "released").joins(lesson: :cancellation)
                       .where("card_payments.settled_at >= cancellations.cancelled_at OR (card_payments.held_at IS NOT NULL " \
                              "AND card_payments.payer_id = lessons.payer_id AND cancellations.cancelled_at > ?)", LATE_CHARGE_FOR.ago)
      never_held = Cancellation.joins(lesson: { payer: :payment_cards }).where(cancelled_at: LATE_CHARGE_FOR.ago..)
                               .where("payment_cards.created_at <= cancellations.cancelled_at")
                               .where(lessons: { payer_id: PaymentCard.active.select(:user_id) })
                               .where.not(lesson_id: WithoutCard.never_asked.select(:id))
      owed = Lesson.where(id: payments.where(status: CardPayment::OPEN_STATUSES).select(:lesson_id))
                   .or(Lesson.where(id: let_go.select(:lesson_id))).or(Lesson.where(id: LostHold.select(:lesson_id)))
                   .or(Lesson.where(id: CardGrace.paid_at_once.select(:id)))
                   .or(Lesson.where(id: never_held.select(:lesson_id))).or(Lesson.where(id: MadeLonger.lessons.select(:id)))
                   .or(Lesson.where(id: WithoutCard.cancelled.select(:id)))
      taken_early = payments.where(status: "held").where.not(taken_early_at: nil)
      Lesson.where(status: "cancelled").where.missing(:unpaid_charge)
            .where(id: Cancellations::Rules.chargeable.select(:lesson_id))
            .where(id: owed.select(:id))
            .where.not(id: payments.where(status: "charged").select(:lesson_id))
            .and(Lesson.where.not(PAID_BY_CREDIT).or(Lesson.where(id: taken_early.select(:lesson_id))))
    end

    # Those of cancellations_owed, narrowed by a where, that a card really still pays something for.
    def self.still_to_charge(now:, **where)
      cancellations_owed.where(**where).includes(:cancellation)
                        .select { _1.cancellation.charged? && Lessons::Payment.new(_1, now: now).card_cents.positive? }
    end

    def initialize(lesson, now:)
      @lesson = lesson
      @now = now
    end

    # The CardPayment, charged. Nil when there is nothing to take: nothing to pay by card, already
    # charged, or the payer has never saved a card. A card that is declined now, or whose bank wants
    # the student's approval, is returned as it is, with no earning: the lesson is then unpaid
    # (Payments::Unpaid) and the earning is recorded when it is paid. Raises Unavailable when Airwallex
    # can't be reached; nothing is recorded and the next call tries again. So it is for a payer whose
    # account is switched off (AccountOff): nothing is taken, not from a hold placed earlier either,
    # until the account is switched on again.
    #
    # A hold HiCoach has on record may be gone at Airwallex with its message never having arrived
    # (most cards drop a hold after 7 days: a lesson waiting on a no-show report, or on an account
    # that was switched off). So when the money can't be taken from it, Airwallex is asked what the
    # hold is now (Sync). If it is gone, it is recorded as let go and the saved card is tried afresh,
    # as for a lesson that reached its charge with no hold. With no card left to try, the hold that
    # was lost is what is returned, so the caller records the lesson as unpaid. So it is for a
    # cancelled lesson whose hold Airwallex's own message had already recorded as let go (dropped):
    # the outcome is the same whoever noticed first.
    #
    # A hold for less than there is to take is let go the same way, and the saved card is asked for all of it.
    #
    # Money Airwallex took early (TakenEarly) is what pays, and nothing more is asked of the card (keep). When it is less
    # than there is to pay, it pays its part and the rest is owed (TakenEarly.pay_part).
    #
    # Two calls for the same lesson at once (Pay now tapped twice, or tapped as CardChargesJob runs) take
    # the money once: the one that finds the other's charge lets its own hold go and answers with that
    # charge (take).
    #
    # What is still owed for a lesson (an UnpaidCharge) can be settled another way while this is on its way:
    # a renewed package's credit (Packages::PayOwed), a disagreement decided for the student
    # (Disagreements::GiveBack), staff marking it paid (Unpaid.mark_paid). Each of them and this charge read
    # what is owed under its lock: they leave a lesson alone whose money is held, and this one takes nothing
    # for a lesson they settled (still_owed?). So the lesson is paid for one way, never two.
    def call
      early = TakenEarly.unspent(@lesson)
      return early_pays(early) if early && !TakenEarly.anothers?(early, @lesson)

      TakenEarly.let_go(early, now: @now) if early
      return nil unless amount.positive? && !@lesson.card_payments.exists?(status: "charged")

      lost = @lesson.card_payments.find_by(status: "held")
      return @taken || lost if lost && covers?(lost) && take(lost)

      # Credit another run gave it can pay for all of it by now (take).
      return nil unless amount.positive?

      payment = hold_now
      # An earlier try for less, whose answer never came, can turn out to be held: it is let go as well.
      payment = hold_now if payment&.held? && payment.taken_early_at.nil? && !covers?(payment)
      payment ||= lost || dropped
      return early_pays(payment) if payment&.held? && payment.taken_early_at

      take(payment) if payment&.held?
      @taken || payment
    end

    # Credit the payer got since booking pays first (Credits::Settle), unless the card has paid already. Under the coach's
    # lock, as credit that arrives is given to booked lessons under it (Credits::TopUp). False, and nothing is done, when
    # another run of the job is taking the money at this moment: it has the payment locked while it asks Airwallex. The
    # payments, also one whose hold is only begun, are locked here until the credit is saved, so a run that goes on after
    # sees it before it takes anything (take).
    def credit_first
      return true if taken_before?

      CoachLock.with(@lesson.coach_profile) do
        # Another run can have ended it since it was read, as owed too: credit that comes then isn't for this lesson.
        next false unless @lesson.reload.status == "confirmed"

        open = @lesson.card_payments.open
        free = open.lock("FOR UPDATE SKIP LOCKED").pluck(:id)
        next false if (CardPayment.uncached { open.pluck(:id) } - free).any?

        # Asked again: the other run can have ended in between.
        remove_instance_variable(:@taken_before)
        Credits::Settle.new(@lesson, now: @now, at_the_end: true).call unless taken_before?
        true
      end
    end

    # Whether the card has paid already. Asked before credit that came since is used for the lesson (credit_first), so
    # it isn't paid for twice. Raises Unavailable when Airwallex can't be reached. Either:
    # - its charge is on record and the lesson isn't ended yet: another run of the job is about to end it, or the server
    #   stopped in between; or
    # - an earlier try took the money though its answer never arrived: the hold is still on record as held, with what was
    #   asked of it (charged_cents, saved before asking), and Airwallex says it was taken.
    def taken_before?
      return @taken_before if defined?(@taken_before)
      return @taken_before = true if CardPayment.uncached { @lesson.card_payments.exists?(status: "charged") }

      tried = CardPayment.uncached { @lesson.card_payments.where(status: "held").where.not(charged_cents: nil).first }
      @taken_before = !tried.nil? && (tried.taken_early_at? || Payments.gateway.intent(tried.intent_id).status == "SUCCEEDED")
    end

    private

    # Money taken early: all of what there is to pay, or its part. A place in a class is never short: what was asked for it
    # is the most it could cost.
    def early_pays(payment)
      short = TakenEarly.for?(@lesson) && TakenEarly.too_little?(payment, @lesson, now: @now)
      (TakenEarly.pay_part(payment, now: @now) if short) || keep(payment)
    end

    # The money taken early pays for the lesson. The coach earns what a hold would have brought. That is less than was
    # taken for a late cancellation when no trip means no distance charge, and for a lesson made shorter while the bank's
    # screen was open: staff settle the rest.
    def keep(payment)
      payment.with_lock do
        next unless payment.held?

        payment.update!(status: "charged", settled_at: @now)
        due = [ amount, payment.charged_cents ].min
        left = payment.charged_cents - due
        # Held first, and taken whole when a charge asked for it (StillHere).
        leave(payment, left, held: payment.held_at.present? && payment.held_at < payment.taken_early_at)
        earn(due) if due.positive?
      end
      payment
    end

    # What the lesson doesn't cost of money taken early, or (held) of a hold Airwallex took whole.
    def leave(payment, cents, held: false) = LeftOverPayment.record(payment, cents, LeftOverPayment.why(payment, @lesson, cents, held: held))

    # What there is to pay as the lesson stands at this moment.
    def amount_now
      @lesson.reload
      @amount = nil
      amount
    end

    def amount = @amount ||= Lessons::Payment.new(@lesson, now: @now).card_cents
    def hold_now = PlaceHold.new(@lesson, now: @now).call

    # The hold of a cancelled lesson that was let go at or after its cancellation (as cancellations_owed
    # reads it). Nil for a lesson that went ahead: its holds are let go for other reasons too.
    def dropped
      at = @lesson.cancellation&.cancelled_at
      at && @lesson.card_payments.where(status: "released", settled_at: at..).order(:settled_at).last
    end

    # False when the hold is for less than there is to take: it is let go first, as the holds check does before the
    # lesson starts (CardHoldsJob), so the price is never blocked twice.
    def covers?(payment)
      return true if payment.amount_cents >= amount || taken_before?

      Identity::Access.check_payer!(payment.payer)
      ReleaseHold.new(payment, now: @now).call
      false
    end

    # False when Airwallex no longer has the hold: nothing was taken and it is recorded as let go.
    def take(payment)
      Identity::Access.check_payer!(payment.payer)
      unless still_owed?
        ReleaseHold.new(payment, now: @now).call
        return true
      end

      # Saved before Airwallex is asked, so a try whose answer never arrives is known to have been made (taken_before?).
      # Read again: another call can have made that try after this one read the payment.
      cents = taken_before? ? payment.reload.charged_cents : [ amount, payment.amount_cents ].min
      CardPayment.where(id: payment.id, status: "held").update_all(charged_cents: cents)
      payment.with_lock do
        next unless payment.held?

        # Another call took the lesson's money after this one read that nothing was charged. A lesson has
        # one open payment at a time (the database's unique index), so that charge was recorded before
        # this hold could begin, and is seen here: this hold is let go and nothing is taken twice.
        @taken = @lesson.card_payments.where.not(id: payment.id).find_by(status: "charged")
        next if @taken
        # Credit another run gave the lesson since pays for part of it: the next run asks for the rest (credit_first).
        raise Unavailable, "credit came for it at the same moment" unless taken_before? || cents == [ amount_now, payment.amount_cents ].min

        over = more_taken(cents, Payments.gateway.capture(payment.intent_id, cents))
        payment.update!(status: "charged", charged_cents: cents + over, settled_at: @now)
        leave(payment, over, held: true)
        earn(cents)
      end
      # Not with the payment's row held: money taken early becomes credit under the coach's lock (TakenEarly.let_go).
      ReleaseHold.new(payment, now: @now).call if @taken
      true
    rescue AccountOff
      raise
    rescue Unavailable
      raise if Sync.new(payment, now: @now).call.held?

      false
    end

    # Airwallex had taken all that was held for the lesson before HiCoach asked for its price, which is less by now: how
    # much more. That part is left, as of any money taken early (keep).
    def more_taken(cents, taken) = [ taken.to_i - cents, 0 ].max

    # Once the money is taken: the coach's earning, and what was owed marked paid.
    def earn(cents)
      # What is owed for the lesson is locked once the money is taken (never while Airwallex is asked), in
      # the order Sync takes the two: the payment, then what is owed. So staff covering the coach in the
      # same instant (Unpaid.cover, under that lock) and this charge can't both pay the coach, and what
      # was owed is marked paid with the charge, not in a later step that might never run.
      #
      # Staff covering a lesson of an account switched off a moment ago (SwitchedOff.cover) record what is
      # owed under the lesson's lock, so it may not be there to read yet. The lesson's row is locked first,
      # with the lock the earning's own insert takes on it (its foreign key): that waits for the cover to
      # end, and what is owed is read after, covered or not.
      @lesson.class.where(id: @lesson.id).lock("FOR KEY SHARE").pick(:id)
      owed = @lesson.reload_unpaid_charge
      owed&.lock!
      # HiCoach has already paid the coach for an unpaid lesson it covered: this money is HiCoach's.
      self.class.earn(@lesson, cents, now: @now) unless owed&.covered?
      owed.update!(paid_at: @now) if owed && !owed.paid?
      self.class.tell_of_less(@lesson, cents, amount)
    end

    # False when what was owed for the lesson has been settled another way since this charge began, or
    # credit now pays for all of it: nothing is taken, and the hold is let go. Read under the lock of what
    # is owed, in a short transaction of its own that ends before Airwallex is asked. By then this lesson's
    # hold is on record, so whoever locks what is owed after this sees the hold and leaves the lesson to
    # the card. The lesson is read again too: credit may have paid part of it (PayOwed), and the rest is
    # what is taken.
    def still_owed?
      owed = @lesson.reload_unpaid_charge
      return true unless owed

      owed.with_lock do
        # Another call's charge paid it: take lets this hold go and answers with that charge.
        next true if @lesson.card_payments.exists?(status: "charged")

        @lesson.reload
        @amount = nil
        !owed.paid? && amount.positive?
      end
    end
  end
end
