module Payments
  # Takes the money for a lesson from the hold on the payer's card, and records what the coach
  # earned (spec, "Charging and credits", 6, and "What happens to the held amount"): at the lesson's
  # end, or for a cancellation that is charged (weather, or the student cancelling inside the
  # coach's window). The amount is the part credits don't cover, never more than was held.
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
    # The charge for a lesson, or for a student's place in a group class.
    def self.for(subject, now:) = (subject.is_a?(GroupClassPlace) ? ClassCharge : self).new(subject, now: now)

    # Records the coach's earning for cents paid for a lesson or a place in a class: the cents less
    # HiCoach's fee.
    def self.earn(subject, cents, now:)
      what = if subject.is_a?(GroupClassPlace)
        { coach_profile: subject.group_class.coach_profile, group_class_place: subject, source: "class_charge" }
      else
        { coach_profile: subject.coach_profile, lesson: subject,
          source: subject.status == "cancelled" ? "cancellation_charge" : "lesson_charge" }
      end
      CoachEarning.create!(**what, earned_at: now, amount_cents: Fees.coach_receives_cents(cents))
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
    def call
      return nil unless amount.positive? && !@lesson.card_payments.exists?(status: "charged")

      payment = @lesson.card_payments.find_by(status: "held") || hold_now
      return payment unless payment&.held?

      take(payment)
    end

    private

    def amount = @amount ||= Lessons::Payment.new(@lesson, now: @now).card_cents
    def hold_now = PlaceHold.new(@lesson, now: @now).call

    def take(payment)
      Identity::Access.check_payer!(payment.payer)
      payment.with_lock do
        next payment unless payment.held?

        cents = [ amount, payment.amount_cents ].min
        Payments.gateway.capture(payment.intent_id, cents)
        payment.update!(status: "charged", charged_cents: cents, settled_at: @now)
        # HiCoach has already paid the coach for an unpaid lesson it covered: this money is HiCoach's.
        self.class.earn(@lesson, cents, now: @now) unless @lesson.reload_unpaid_charge&.covered?
        payment
      end
    end
  end
end
