module Payments
  # A lesson that went ahead but whose card payment didn't go through at its end (spec, "A lesson
  # that is still unpaid", decided 9 Dec 2026). No lesson goes ahead without its money held, so
  # this is the last resort: a lesson that still got to its end with no hold (the holds check wasn't
  # running) and a card that then said no.
  #
  # - HiCoach's staff see it in the admin panel (Unpaid lessons).
  # - The payer is told (lesson_unpaid) and can't book again until it is paid.
  # - The coach's earning is recorded when the money arrives, not before (Payments::Charge).
  #
  # It is paid from "Your card": by Pay now, or by adding another card, which pays it at once. The
  # card is never tried again on its own.
  module Unpaid
    # Records that the lesson's charge didn't go through; payment is the CardPayment that failed.
    # Returns the UnpaidCharge, or nil when there is nothing to owe. Safe to call again.
    def self.record(lesson, payment, now:)
      cents = Lessons::Payment.new(lesson, now: now).card_cents
      return nil unless cents.positive?

      reason = payment.status == "needs_action" ? "needs_approval" : payment.failure_code.presence || "declined"
      charge = UnpaidCharge.create_with(payer: payment.payer, amount_cents: cents, reason: reason)
                           .find_or_create_by!(lesson: lesson)
      tell(charge) if charge.previously_new_record?
      charge
    end

    # Tries every lesson this payer still owes again on the card they have now, oldest first.
    # Returns the UnpaidCharges tried; paid? says which went through. Raises Unavailable when
    # Airwallex can't be reached: what was paid before that stays paid.
    def self.pay(user, now:)
      UnpaidCharge.owing.where(payer: user).includes(:lesson).order(:created_at).to_a.each { settle(_1, now: now) }
    end

    # Tries one unpaid lesson again. Returns the UnpaidCharge.
    def self.settle(charge, now:)
      lesson = charge.lesson
      # A payment still waiting from an earlier try belongs to the card of that time.
      lesson.card_payments.open.where.not(status: "held").find_each { ReleaseHold.new(_1, now: now).call }
      payment = Charge.new(lesson, now: now).call
      charge.update!(paid_at: now) if payment&.status == "charged" || lesson.card_payments.exists?(status: "charged")
      charge
    end

    def self.tell(charge)
      lesson = charge.lesson
      Rails.logger.error("Unpaid lesson #{lesson.id}: #{charge.amount_cents} cents owed (#{charge.reason})")
      Notify.record(user: charge.payer, kind: "lesson_unpaid", lesson: lesson,
                    data: { starts_at: lesson.starts_at.in_time_zone.iso8601, ends_at: lesson.ends_at.in_time_zone.iso8601,
                            amount_cents: charge.amount_cents, coach_name: lesson.coach_profile.user.name })
    end
    private_class_method :tell
  end
end
