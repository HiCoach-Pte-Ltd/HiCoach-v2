# Every 5 minutes while payments are on (spec, "Charging and credits", 6: "The lesson counts as
# completed at its end time" and is charged then):
#
# - A confirmed lesson whose end time has passed is charged for the part credits don't cover
#   (Payments::Charge) and becomes completed. Credit the payer got since booking is used first
#   (Credits::Settle; spec, 6: "the reserved credits, then credits the student bought after booking,
#   then the card for the rest"). With nothing to pay by card, or a payer who has never
#   saved a card, it just becomes completed. The money is already held, so this can't be declined;
#   a lesson that got here with no hold (the holds check wasn't running) and is declined now is
#   completed and recorded as unpaid (Payments::Unpaid, decided 9 Dec 2026): staff see it in the
#   admin panel, the payer can't book until it is paid, and the coach's earning waits for the money.
#   A lesson whose student says the coach didn't show up waits until that is settled (NoShowReport).
# - A cancelled lesson whose cancellation is charged (weather, or the student cancelling inside the
#   coach's window) is charged from its hold.
# - A hold that turns out to be gone at Airwallex, its message never having arrived (a lesson that
#   waited on a no-show report, or on an account that was switched off), is recorded as let go and
#   the saved card is tried afresh (Payments::Charge). If that fails, or no card is left, the lesson
#   or the late cancellation is recorded as unpaid.
# - One charged with no hold, because the hold was lost close to the lesson (LostHold), has the card
#   tried then, and is recorded as unpaid if that fails.
# - An unpaid lesson whose late payment got as far as the hold (Airwallex stopped answering before
#   the money was taken) has it taken.
#
# When Airwallex can't be reached, that lesson is left as it is for the next run.
class CardChargesJob < ApplicationJob
  queue_as :default

  def perform
    return unless Payments.on?

    now = Time.current
    finish_lessons(now)
    charge_cancellations(now)
    charge_cancellations_without_a_hold(now)
    finish_late_payments(now)
  end

  private

  def finish_lessons(now)
    ended = Lesson.where(status: "confirmed", ends_at: ..now)
    ended.where.not(id: NoShowReport.waiting.select(:lesson_id)).find_each do |lesson|
      Credits::Settle.new(lesson, now: now).call
      payment = Payments::Charge.new(lesson, now: now).call
      Lesson.transaction do
        lesson.update!(status: "completed")
        owe(lesson, payment, now)
      end
    rescue Payments::Unavailable => e
      Rails.logger.warn("CardChargesJob: lesson #{lesson.id} not charged yet: #{e.message}")
    end
  end

  def charge_cancellations(now)
    held = CardPayment.where(status: "held").joins(:lesson).where(lessons: { status: "cancelled" })
    held.includes(lesson: :cancellation).find_each do |payment|
      next unless payment.lesson.cancellation&.charged?

      # Not charged only when the hold turned out to be gone at Airwallex and the card couldn't be
      # held again: then it is owed, as a lesson's is.
      owe(payment.lesson, Payments::Charge.new(payment.lesson, now: now).call, now)
    rescue Payments::Unavailable => e
      Rails.logger.warn("CardChargesJob: cancellation of lesson #{payment.lesson_id} not charged yet: #{e.message}")
    end
  end

  def charge_cancellations_without_a_hold(now)
    Lesson.where(status: "cancelled").joins(:lost_hold).where.missing(:unpaid_charge).includes(:cancellation)
          .where.not(id: CardPayment.where(status: %w[held charged]).for_lessons.select(:lesson_id)).find_each do |lesson|
      next unless lesson.cancellation&.charged?

      owe(lesson, Payments::Charge.new(lesson, now: now).call, now)
    rescue Payments::Unavailable => e
      Rails.logger.warn("CardChargesJob: cancellation of lesson #{lesson.id} not charged yet: #{e.message}")
    end
  end

  # Records what a charge that didn't go through leaves owed. With no card left to try (payment is
  # nil), only a lesson whose hold was lost, or that HiCoach decided is charged after all, is owed for: any
  # other was booked before payments were on.
  def owe(lesson, payment, now)
    return if payment&.status == "charged" || (payment.nil? && lesson.lost_hold.nil? && !lesson.disagreement&.charged?)

    Payments::Unpaid.record(lesson, payment, now: now)
  end

  def finish_late_payments(now)
    held = CardPayment.where(status: "held").select(:lesson_id)
    UnpaidCharge.owing.where(lesson_id: held).includes(:lesson).find_each do |charge|
      Payments::Unpaid.settle(charge, now: now)
    rescue Payments::Unavailable => e
      Rails.logger.warn("CardChargesJob: unpaid lesson #{charge.lesson_id} not charged yet: #{e.message}")
    end
  end
end
