module Payments
  # Why CardHoldsJob cancels a booked lesson at its next run: a change left it with nothing held past the time by when its
  # money had to be (PlaceHold.deadline). Asked by whoever changes one, before it stays so (Admin::ChangeLesson).
  # shortcut: only what is certain. A saved card that wasn't asked yet can still say no; say so too if that is ever seen.
  module TooLateToHold
    # :no_card, :approval (the bank waits for whoever pays) or :declined (a card from the old app, CardGrace); nil when it
    # isn't cancelled for its money.
    def self.why(lesson, now:)
      return unless lesson.status == "confirmed" && PlaceHold.due?(lesson, now) && PlaceHold.deadline(lesson) <= now
      return if lesson.card_payments.any?(&:held?) || LostHold.payment_for(lesson) || goes_on_without?(lesson)

      card = PlaceHold.card_for(lesson.payer) or return :no_card
      waiting = lesson.card_payments.find { _1.status == "needs_action" && _1.payment_card_id == card.id }
      if waiting then :approval if approval_too_late?(lesson, waiting, now)
      elsif CardGrace.moved_card_failed?(lesson) && CardGrace.declined_payment(lesson) then :declined
      end
    end

    # The week goes out as a link, it is taught and owed, or nobody was ever set up to pay for it by card.
    def self.goes_on_without?(lesson)
      Series::WeekAsLink.for?(lesson) || CardGrace.paid_at_once?(lesson) || PlaceHold.left_alone?(lesson)
    end

    # Not somebody who wasn't asked in time because Airwallex couldn't be reached: they have longer, and then the coach decides.
    def self.approval_too_late?(lesson, payment, now)
      by = PlaceHold.approve_by(lesson, payment)
      by <= now && (by == PlaceHold.deadline(lesson) || payment.told_before?(by))
    end
    private_class_method :goes_on_without?, :approval_too_late?
  end
end
