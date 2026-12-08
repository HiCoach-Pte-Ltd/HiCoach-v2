# Every 5 minutes while payments are on (spec, "Charging and credits"):
#
# - Confirmed lessons starting within 6 days, with a part to pay by card and no hold yet, get their
#   hold (Payments::PlaceHold). A declined card cancels the lesson (Payments::HoldFailed). A lesson
#   whose payer has never saved a card (booked before payments were on) is left as it is.
# - Holds left on lessons that are cancelled or declined and not charged for it are released
#   (Payments::ReleaseHold), and so is a hold left by a lesson link's confirmation that didn't go
#   through, or a payment still waiting on a lesson that has ended.
#
# When Airwallex can't be reached, that lesson is left for the next run.
class CardHoldsJob < ApplicationJob
  queue_as :default

  # A lesson link's hold is placed just before it confirms; one still unconfirmed after this long
  # was left behind.
  LEFT_BEHIND_AFTER = 15.minutes

  def perform
    return unless Payments.on?

    now = Time.current
    place(now)
    release(now)
  end

  private

  def place(now)
    due = Lesson.where(status: "confirmed").where.not(payer_id: nil)
                .where(starts_at: now..(now + Lessons::Payment::HOLD_DAYS_BEFORE.days))
                .where.not(id: CardPayment.where(status: %w[held needs_action]).select(:lesson_id))
    due.find_each do |lesson|
      next unless Payments::PlaceHold.due?(lesson, now)

      payment = Payments::PlaceHold.new(lesson, now: now).call
      Payments::HoldFailed.new(lesson, now: now).call if payment&.status == "failed"
    rescue Payments::Unavailable => e
      Rails.logger.warn("CardHoldsJob: hold for lesson #{lesson.id} not placed: #{e.message}")
    end
  end

  def release(now)
    CardPayment.open.includes(lesson: :cancellation).find_each do |payment|
      next unless left_over?(payment, now)

      Payments::ReleaseHold.new(payment, now: now).call
    rescue Payments::Unavailable => e
      Rails.logger.warn("CardHoldsJob: hold #{payment.id} not released: #{e.message}")
    end
  end

  # A charged cancellation keeps its hold: the charge is taken from it.
  def left_over?(payment, now)
    lesson = payment.lesson
    case lesson.status
    when "cancelled" then !lesson.cancellation&.charged?
    # A lesson that ended with its payment still waiting (CardChargesJob charges what is held).
    when "declined" then true
    when "completed" then !payment.held?
    when "waiting_for_student", "waiting_for_coach" then payment.updated_at < now - LEFT_BEHIND_AFTER
    else false
    end
  end
end
