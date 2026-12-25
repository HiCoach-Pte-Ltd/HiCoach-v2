module Disagreements
  # HiCoach decides for the coach (spec, "Weather reports, coach no-show and contests", Joshua,
  # 11 Dec 2026): a lesson cancelled because the coach didn't show up went ahead after all. It is
  # booked again and then charged like any other lesson: CardChargesJob does it within 5 minutes of
  # its end, credit first, then the card, and a card that says no leaves it unpaid.
  class ChargeAfterAll
    # Of a lesson the old app was paid for, before the decision.
    OLD_APP = "The student was told that HiCoach gives back what the old app took for this lesson. Check in Stripe first whether it went back: " \
              "if it did and the lesson went ahead after all, nobody pays for it.".freeze

    # For a lesson, or for a student's place in a group class.
    def self.for(subject, now:) = (subject.is_a?(GroupClassPlace) ? ClassChargeAfterAll : self).new(subject, now: now)

    def initialize(lesson, now:)
      @lesson = lesson
      @now = now
    end

    def open? = no_show? && money_waiting.nil?

    def no_show?
      @lesson.status == "cancelled" && @lesson.cancellation&.reason == "coach_no_show" &&
        @lesson.payer_id.present? && !Cancellations::Rules.free?(@lesson)
    end

    # Money a charge asked for whose answer was lost before the no-show report was accepted, while nobody knows yet whether it
    # was taken, or while the student's bank is dealing with it. Charged now, the card could pay twice. Any other pays for
    # the lesson (Payments::StillHere), unless it is on its way back to the card already: then the card pays as usual.
    def money_waiting
      payment = @lesson.card_payments.find do |asked|
        left = asked.left_over_payment
        asked.asked_for? || (left && !left.settled? && left.card_refund_id.nil? && left.why == LeftOverPayment::ASKED_FOR && !Payments::StillHere.here?(asked))
      end
      return unless payment
      if (left = payment.left_over_payment)
        if payment.card_disputes.all?(&:over?)
          return "#{payer_name}'s bank has decided about the #{Copy.money(left.amount_cents)} already taken from the card for this lesson (see Disputes), but that money is " \
                 "still on the Unpaid page, so it can't be charged after all yet: the card could pay twice. Mark it settled there first."
        end
        return "#{payer_name}'s bank is dealing with the #{Copy.money(left.amount_cents)} already taken from the card for this lesson (see Disputes), so it can't be " \
               "charged after all yet: the card could pay twice. Decide once the dispute is over."
      end

      "HiCoach asked the card for #{Copy.money(payment.charged_cents)} for this lesson and the answer was lost, so it can't be charged after all " \
        "yet: the card could pay twice. HiCoach asks again within minutes. Try again then."
    end

    # "Charge it after all: S$80, from Lisa's credit first, then the card". A promo code comes off what the card
    # pays, never off what credit pays (spec, "Promo codes", rule 3). Credit that is money taken early for this lesson
    # was paid by card after the code, so it counts as that.
    def label
      return "It went ahead after all: nobody pays for it, #{Copy.money(given_back.amount_cents)} was given back" if given_back
      return "It went ahead after all: nothing more to pay, it was paid for in the old app" if @lesson.paid_in_old_app

      payment = as_charged
      cents = Lesson.price_cents_for(@lesson.rate_cents, payment.credit_minutes) + payment.lesson_part_cents -
              payment.promo_off_in_all_cents + @lesson.surcharge_cents
      return "Charge it after all: nothing to pay, #{@lesson.promo_code.code} takes off the whole price" if cents.zero?

      if here
        first = "#{payer_name}'s credit first, then " if as_charged.credit_minutes.positive?
        return "Charge it after all: #{Copy.money(cents)}, from #{first}the #{Copy.money(here.taken_cents)} already taken from #{payer_name}'s card"
      end

      card = if not_charged_cents.nil? then "then the card"
      elsif Identity::Access.closed?(payer) then "but the card of a closed account can't be charged"
      else "then the card once the account is on again"
      end
      "Charge it after all: #{Copy.money(cents)}, from #{payer_name}'s credit first, #{card}"
    end

    # What the card's part comes to while the payer's account is switched off or closed, so that it isn't charged
    # (Identity::Access.check_payer!). Nil when it can be charged, or the card has nothing to pay. The same before and
    # after the decision. Money taken early for it pays for it with the account off too, so only what is more than that.
    def not_charged_cents
      return unless Payments.on? && Identity::Access.refused?(payer) && !@lesson.paid_in_old_app

      cents = @lesson.fee.charge_cents(as_charged.card_lesson_cents + @lesson.surcharge_cents)
      cents -= (Payments::TakenEarly.waiting(@lesson) || @its_payment || here)&.taken_cents || 0
      cents if cents.positive?
    end

    # What charging it does then, for staff before they pick it; nil when the card is charged as usual.
    def note
      return money_waiting if no_show? && money_waiting
      if open? && given_back
        return "What the old app took for this lesson, #{Copy.money(given_back.amount_cents)}, was given back in Stripe on #{Copy.day(given_back.given_back_at)}. " \
               "If it went ahead after all, nobody pays for it."
      end
      return OLD_APP if open? && @lesson.is_a?(Lesson) && @lesson.paid_in_old_app
      return unless open? && (cents = not_charged_cents)

      shut = "#{payer_name}'s account is #{Identity::Access.shut_how(payer)}, so"
      if Identity::Access.closed?(payer)
        "#{shut} #{Copy.money(cents)} can't be charged, now or later. If you charge it after all, #{coach_name} is only paid if HiCoach pays: #{where}"
      else
        "#{shut} #{Copy.money(cents)} can't be charged now. If you charge it after all, the card is charged once the account is on again, " \
          "and #{coach_name} is paid then. HiCoach can pay #{coach_name} before that: #{where}"
      end
    end

    # The same once it is decided.
    def not_charged_line
      return unless (cents = not_charged_cents)

      "#{Copy.money(cents)} isn't charged, because #{payer_name}'s account is #{Identity::Access.shut_how(payer)}. " \
        "HiCoach can pay #{coach_name}: #{where}"
    end

    # Call it inside CoachLock, with the disagreement locked. Raises Admin::Refused.
    def call(_disagreement = nil)
      raise Admin::Refused, "Only a lesson cancelled because the coach didn't show up can be charged after all." unless no_show?
      raise Admin::Refused, money_waiting if money_waiting

      @lesson.cancellation.destroy!
      # The money first: booking it again reserves credit for whatever isn't paid by then (Credits::Settle).
      Payments::StillHere.use(@lesson.reload, now: @now)
      @lesson.reload.update!(status: "confirmed")
      Payments::TakenEarly.cover(@lesson, now: @now)
    end

    private

    # What was already taken for it and HiCoach still has.
    def here
      return @here if defined?(@here)

      @here = Payments::StillHere.payment(@lesson)
    end

    def given_back = (@lesson.old_app_given_back if @lesson.is_a?(Lesson))
    def payer = @lesson.payer
    def payer_name = Copy.first_name(payer.name)
    def coach_name = Copy.first_name(@lesson.coach_profile.user.name)
    def where = "open #{payer_name}'s page, under Account."

    # The lesson as it would be paid: booked again, with what it was booked with and the credit there is now, out of the
    # batches it would take it from (Credits::Settle). What it holds again once that is decided counts too, so this says
    # the same before and after. None of it is in what is left of an open batch, so nothing counts twice. Of the money
    # taken early for it, that is what is still there and comes to it again: as credit it uses, or, never used, as its
    # payment again, which leaves other credit to pay only for the minutes beside it. When there is too little of that
    # credit, the money is credit too and the card pays the rest (TakenEarly.cover).
    # shortcut: a few small questions to the database for each such lesson on the Disagreements page; load them for the page when hundreds wait.
    def as_charged
      @as_charged ||= begin
        uses = @lesson.credit_uses
        back = Credits::Settle.back_with(uses, Credits::Settle.kept(@lesson), now: @now)
        kept = (uses.reject(&:returned?).map { [ _1, _1.minutes ] } + back).map { |use, minutes| [ use.credit_batch, minutes ] }
        open = Credits.open_batches(payer_id: @lesson.payer_id, coach_profile_id: @lesson.coach_profile_id, sport_id: @lesson.sport_id, now: @now).to_a
        paid = Payments::TakenEarly.comes_back(@lesson, now: @now) || here
        wanted = paid ? Payments::TakenEarly.credit_beside(paid, @lesson, now: @now) : Credits::Settle.wanted_minutes(@lesson)
        # Freed for this lesson once it is booked again (TakenEarly.take_back). Here only as it is read, never saved.
        freed = Payments::TakenEarly.credit_instead(@lesson, now: @now)
        open.each { _1.lesson_id = nil if _1 == freed }
        own, others = open.partition { paid && _1.package_purchase&.card_payment_id == paid.id }
        shares = kept + Credits::Settle.shares(@lesson, others, wanted - kept.sum(&:last))
        @its_payment = paid if shares.sum(&:last) >= wanted
        shares += own.map { [ _1, _1.left_minutes ] } unless @its_payment
        early = shares.filter_map do |batch, minutes|
          Lessons::Payment::Early.of(batch.package_purchase, minutes) if batch.package_purchase&.card_payment&.lesson_id == @lesson.id
        end
        Lessons::Payment.new(@lesson, now: @now, credit: shares.sum(&:last), early: early)
      end
    end
  end
end
