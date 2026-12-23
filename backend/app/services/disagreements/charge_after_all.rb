module Disagreements
  # HiCoach decides for the coach (spec, "Weather reports, coach no-show and contests", Joshua,
  # 11 Dec 2026): a lesson cancelled because the coach didn't show up went ahead after all. It is
  # booked again and then charged like any other lesson: CardChargesJob does it within 5 minutes of
  # its end, credit first, then the card, and a card that says no leaves it unpaid.
  class ChargeAfterAll
    # For a lesson, or for a student's place in a group class.
    def self.for(subject, now:) = (subject.is_a?(GroupClassPlace) ? ClassChargeAfterAll : self).new(subject, now: now)

    def initialize(lesson, now:)
      @lesson = lesson
      @now = now
    end

    def open?
      @lesson.status == "cancelled" && @lesson.cancellation&.reason == "coach_no_show" &&
        @lesson.payer_id.present? && !Cancellations::Rules.free?(@lesson)
    end

    # "Charge it after all: S$80, from Lisa's credit first, then the card". A promo code comes off what the card
    # pays, never off what credit pays (spec, "Promo codes", rule 3). Credit that is money taken early for this lesson
    # was paid by card after the code, so it counts as that.
    def label
      return "It went ahead after all: nothing more to pay, it was paid for in the old app" if @lesson.paid_in_old_app

      payment = as_charged
      cents = Lesson.price_cents_for(@lesson.rate_cents, payment.credit_minutes) + payment.lesson_part_cents -
              payment.promo_off_in_all_cents + @lesson.surcharge_cents
      return "Charge it after all: nothing to pay, #{@lesson.promo_code.code} takes off the whole price" if cents.zero?

      card = if not_charged_cents.nil? then "then the card"
      elsif Identity::Access.closed?(payer) then "but the card of a closed account can't be charged"
      else "then the card once the account is on again"
      end
      "Charge it after all: #{Copy.money(cents)}, from #{payer_name}'s credit first, #{card}"
    end

    # What the card's part comes to while the payer's account is switched off or closed, so that it isn't charged
    # (Identity::Access.check_payer!). Nil when it can be charged, or the card has nothing to pay. The same before and
    # after the decision.
    def not_charged_cents
      return unless Payments.on? && Identity::Access.refused?(payer) && !@lesson.paid_in_old_app

      @lesson.fee.charge_cents(as_charged.card_lesson_cents + @lesson.surcharge_cents).nonzero?
    end

    # What charging it does then, for staff before they pick it; nil when the card is charged as usual.
    def note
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
      raise Admin::Refused, "Only a lesson cancelled because the coach didn't show up can be charged after all." unless open?

      @lesson.cancellation.destroy!
      @lesson.reload.update!(status: "confirmed")
    end

    private

    def payer = @lesson.payer
    def payer_name = Copy.first_name(payer.name)
    def coach_name = Copy.first_name(@lesson.coach_profile.user.name)
    def where = "open #{payer_name}'s page, under Account."

    # The lesson as it would be paid: booked again, with the credit there is now and what it was booked with
    # (Credits::Settle).
    # shortcut: two small questions to the database for each such lesson on the Disagreements page; load them for the page when hundreds wait.
    def as_charged
      @as_charged ||= Lessons::Payment.new(@lesson, now: @now, credit: Credits::Settle.would_hold(@lesson, now: @now))
    end
  end
end
