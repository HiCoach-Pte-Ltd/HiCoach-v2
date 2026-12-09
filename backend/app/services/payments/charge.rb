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
    # Records the coach's earning for cents paid for the lesson: the cents less HiCoach's fee.
    def self.earn(lesson, cents, now:)
      CoachEarning.create!(coach_profile: lesson.coach_profile, lesson: lesson, earned_at: now,
                           source: lesson.status == "cancelled" ? "cancellation_charge" : "lesson_charge",
                           amount_cents: Fees.coach_receives_cents(cents))
    end

    def initialize(lesson, now:)
      @lesson = lesson
      @now = now
    end

    # The CardPayment, charged. Nil when there is nothing to take: nothing to pay by card, already
    # charged, or the payer has never saved a card. A card that is declined now, or whose bank wants
    # the student's approval, is returned as it is, with no earning: the lesson is then unpaid
    # (Payments::Unpaid) and the earning is recorded when it is paid. Raises Unavailable when Airwallex
    # can't be reached; nothing is recorded and the next call tries again.
    def call
      return nil unless amount.positive? && !@lesson.card_payments.exists?(status: "charged")

      payment = @lesson.card_payments.find_by(status: "held") || PlaceHold.new(@lesson, now: @now).call
      return payment unless payment&.held?

      take(payment)
    end

    private

    def amount = @amount ||= Lessons::Payment.new(@lesson, now: @now).card_cents

    def take(payment)
      payment.with_lock do
        next payment unless payment.held?

        cents = [ amount, payment.amount_cents ].min
        Payments.gateway.capture(payment.intent_id, cents)
        payment.update!(status: "charged", charged_cents: cents, settled_at: @now)
        # HiCoach has already paid the coach for an unpaid lesson it covered: this money is HiCoach's.
        self.class.earn(@lesson, cents, now: @now) unless UnpaidCharge.where(lesson: @lesson).where.not(covered_at: nil).exists?
        payment
      end
    end
  end
end
