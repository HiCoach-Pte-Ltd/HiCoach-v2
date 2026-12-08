# Every 5 minutes while payments are on (spec, "Charging and credits", 6: "The lesson counts as
# completed at its end time" and is charged then):
#
# - A confirmed lesson whose end time has passed is charged for the part credits don't cover
#   (Payments::Charge) and becomes completed. With nothing to pay by card, or a payer who has never
#   saved a card, it just becomes completed. The money is already held, so this can't be declined;
#   a lesson that got here with no hold (the holds check wasn't running) and is declined now is
#   completed with a failed payment and no earning, and logged as an error for HiCoach.
# - A cancelled lesson whose cancellation is charged (weather, or the student cancelling inside the
#   coach's window) is charged from its hold.
#
# When Airwallex can't be reached, that lesson is left as it is for the next run.
class CardChargesJob < ApplicationJob
  queue_as :default

  def perform
    return unless Payments.on?

    now = Time.current
    finish_lessons(now)
    charge_cancellations(now)
  end

  private

  def finish_lessons(now)
    Lesson.where(status: "confirmed", ends_at: ..now).find_each do |lesson|
      payment = Payments::Charge.new(lesson, now: now).call
      if payment && payment.status != "charged"
        Rails.logger.error("CardChargesJob: lesson #{lesson.id} ended without a hold and its card payment is #{payment.status}")
      end
      lesson.update!(status: "completed")
    rescue Payments::Unavailable => e
      Rails.logger.warn("CardChargesJob: lesson #{lesson.id} not charged yet: #{e.message}")
    end
  end

  def charge_cancellations(now)
    held = CardPayment.where(status: "held").joins(:lesson).where(lessons: { status: "cancelled" })
    held.includes(lesson: :cancellation).find_each do |payment|
      next unless payment.lesson.cancellation&.charged?

      Payments::Charge.new(payment.lesson, now: now).call
    rescue Payments::Unavailable => e
      Rails.logger.warn("CardChargesJob: cancellation of lesson #{payment.lesson_id} not charged yet: #{e.message}")
    end
  end
end
