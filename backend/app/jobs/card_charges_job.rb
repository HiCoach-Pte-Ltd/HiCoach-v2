# Every 5 minutes while payments are on (spec, "Charging and credits", 6: "The lesson counts as
# completed at its end time" and is charged then):
#
# - A confirmed lesson whose end time has passed is charged for the part credits don't cover
#   (Payments::Charge) and becomes completed. Credit the payer got since booking is used first
#   (Credits::Settle; spec, 6: "the reserved credits, then credits the student bought after booking,
#   then the card for the rest"). With nothing to pay by card, or a payer who was never set up to
#   pay by card, it just becomes completed. The money is already held, so this can't be declined;
#   a lesson that got here with no hold (the holds check wasn't running) and is declined now is
#   completed and recorded as unpaid (Payments::Unpaid, decided 9 Dec 2026): staff see it in the
#   admin panel, the payer can't book until it is paid, and the coach's earning waits for the money.
#   A lesson whose student says the coach didn't show up waits until that is settled (NoShowReport).
# - A cancelled lesson whose cancellation is charged (weather, or the student cancelling inside the
#   coach's window) is charged from its hold. It is taken up every run until it is charged or
#   recorded as unpaid, also when the hold turned out to be gone (Payments::Charge.cancellations_owed).
# - A late cancellation made before the lesson ever had its hold (minutes after it was booked or moved closer) has
#   the saved card charged then, and is recorded as unpaid if the card says no.
# - A lesson or cancellation that came to cost more than its hold is charged from a new one for all of it.
# - A hold that turns out to be gone at Airwallex (a lesson that waited on a no-show report, or on
#   an account that was switched off) is recorded as let go and the saved card is tried afresh
#   (Payments::Charge). If the card says no, or no card is left, the lesson or the late cancellation
#   is recorded as unpaid.
# - One charged with no hold, because the hold was lost close to the lesson (LostHold), has the card
#   tried then, and is recorded as unpaid if that fails.
# - An unpaid lesson whose late payment got as far as the hold (Airwallex stopped answering before
#   the money was taken) has it taken.
#
# Before any of it, Airwallex is asked about each of their payments that waits for the student's bank
# (Payments::AskApprovals), so a lesson the student approved isn't called unpaid because the message about it was lost.
#
# When Airwallex can't be reached, that lesson is left as it is for the next run (charge_or_refused has the one that
# isn't). So is one that fails for another reason, which is reported; the rest are still charged.
class CardChargesJob < ApplicationJob
  include KeepsFailures

  queue_as :default

  def perform
    return unless Payments.on?

    now = Time.current
    over = Lesson.where(ends_at: ..now).or(Lesson.where(status: "cancelled"))
    @asked = Payments::AskApprovals.new(CardPayment.where(lesson_id: over.select(:id)), now: now)
    finish_lessons(now)
    charge_cancellations(now)
    finish_late_payments(now)
  end

  private

  def finish_lessons(now)
    ended = Lesson.where(status: "confirmed", ends_at: ..now)
    ended.where.not(id: NoShowReport.waiting.for_lessons.select(:lesson_id)).find_each do |lesson|
      next if @asked.wait?(lesson, since: lesson.ends_at)

      take_up("Lesson #{lesson.id}")
      charge = Payments::Charge.new(lesson, now: now)
      # Under the coach's lock, as credit that arrives is given to booked lessons under it
      # (Credits::TopUp): the lesson's credit is settled by one or the other, never both at once.
      # Not when the card has paid already and only the answer was lost: credit that came since stays the payer's.
      CoachLock.with(lesson.coach_profile) { Credits::Settle.new(lesson, now: now).call } unless charge.taken_before?
      payment = charge_or_refused(charge, lesson)
      # Under the coach's lock before any row, as everything else that changes the lesson is: ending it uses its credit, and
      # of a package in dispute that takes the coach's lock too. Taken only then, it and the bank's message waited for
      # each other for ever (Payments::Chargeback).
      CoachLock.with(lesson.coach_profile) do
        # Staff covered it while the card was asked (SwitchedOff.cover): they ended it and recorded what is owed.
        next unless lesson.reload.status == "confirmed"

        lesson.update!(status: "completed")
        owe(lesson, payment, now)
      end
    rescue Payments::Unavailable => e
      Rails.logger.warn("CardChargesJob: lesson #{lesson.id} not charged yet: #{e.message}")
      not_done("Lesson #{lesson.id}", e)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { lesson_not_charged: "Lesson #{lesson.id}" })
    end
  end

  # The charge's payment. Airwallex refusing outright a card that came over from the old app is that card's no, as a bank's
  # is (M214): the payment it was asked for, so the lesson ends and is owed. Without this it was asked again for ever, the
  # lesson never ended, and nobody paid the coach. Any other card it refuses still waits for the next run.
  def charge_or_refused(charge, lesson)
    charge.call
  rescue Payments::CardRefused
    payment = lesson.card_payments.find_by(status: "starting")
    raise unless payment&.payment_card&.moved_from_v1?

    payment
  end

  def charge_cancellations(now)
    Payments::Charge.cancellations_owed.includes(:cancellation).find_each do |lesson|
      # A free lesson's cancellation isn't charged.
      next unless lesson.cancellation.charged?
      next if @asked.wait?(lesson, since: lesson.cancellation.cancelled_at)

      take_up("Lesson #{lesson.id}")
      # Not charged only when the card couldn't be held, or said no: then it is owed, as a lesson's is.
      owe(lesson, Payments::Charge.new(lesson, now: now).call, now)
    rescue Payments::Unavailable => e
      Rails.logger.warn("CardChargesJob: cancellation of lesson #{lesson.id} not charged yet: #{e.message}")
      not_done("Lesson #{lesson.id}", e)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { cancellation_not_charged: "Lesson #{lesson.id}" })
    end
  end

  # Records what a charge that didn't go through leaves owed. With no card left to try (payment is
  # nil), only a lesson its payer once had a hold for, must be paid for though the move left it no time for a hold
  # (Payments::CardGrace), that staff made longer than its credit, that HiCoach decided is charged after all, or that was taught because nothing cancelled it in
  # time (missed_by_holds_check?), is owed for: any other was booked before payments were on.
  def owe(lesson, payment, now)
    return if payment&.status == "charged"
    return if payment.nil? && lesson.lost_hold.nil? && !lesson.disagreement&.charged? && !held_once?(lesson) &&
              !Payments::CardGrace.paid_at_once?(lesson) &&
              !Payments::MadeLonger.at(lesson) && !missed_by_holds_check?(lesson)

    # As staff do who cover it in the same moment (SwitchedOff.cover): the coach's lock, then the rows.
    CoachLock.with(lesson.coach_profile) { Payments::Unpaid.record(lesson, payment, now: now) }
  end

  # Taught with no card to charge, though CardHoldsJob cancels such a lesson 24 hours before: the jobs were off from then
  # until it started. Whose lessons those are is that job's rule (place). A week that would have gone out as a link isn't
  # owed: its payer was never asked to accept it (Series::WeekAsLink).
  def missed_by_holds_check?(lesson)
    lesson.status == "completed" && (lesson.payer&.airwallex_customer_id || lesson.payer&.moved_from_v1?) && !Series::WeekAsLink.for?(lesson)
  end

  def held_once?(lesson) = lesson.card_payments.where(payer_id: lesson.payer_id).where.not(held_at: nil).exists?

  def finish_late_payments(now)
    held = CardPayment.where(status: "held").select(:lesson_id)
    UnpaidCharge.owing.where(lesson_id: held).includes(:lesson).find_each do |charge|
      take_up("Lesson #{charge.lesson_id}")
      Payments::Unpaid.settle(charge, now: now)
    rescue Payments::Unavailable => e
      Rails.logger.warn("CardChargesJob: unpaid lesson #{charge.lesson_id} not charged yet: #{e.message}")
      not_done("Lesson #{charge.lesson_id}", e)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { late_payment_not_taken: "Lesson #{charge.lesson_id}" })
    end
  end
end
