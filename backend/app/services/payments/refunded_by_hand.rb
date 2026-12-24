module Payments
  # What went back to the card at Airwallex that HiCoach didn't send: a refund somebody made in Airwallex's web app. The
  # student would get it twice if HiCoach sent it too, so staff are offered only the rest (Disagreements::Decide), and
  # Airwallex is asked again before a refund goes (SendRefund). Whether Airwallex lists every refund made in its web app
  # isn't known yet, so the page also tells staff to look there.
  module RefundedByHand
    # paid: what the payment was for (CardRefund#paid). Money that paid for nothing (LeftOverPayment) is given back there
    # as well, and is no part of the lesson's; not when HiCoach sends it back itself (its card_refund), unless staff settled
    # that refund by hand. What they gave of it before the bank's part came back (by_hand_cents) always counts as that.
    # Raises Unavailable when Airwallex can't be asked.
    def self.cents(paid)
      left = paid.left_over_payment if paid.is_a?(CardPayment)
      given = left&.card_refund && !left.card_refund.settled_by_hand? ? left.by_hand_cents : left&.amount_cents.to_i
      [ made(paid).sum(&:amount_cents) - given, 0 ].max
    end

    # Airwallex's ids of them.
    def self.ids(paid) = made(paid).map { _1.refund.id }

    # Those Airwallex hasn't accepted yet: they can still fail, and the student then never gets the money.
    def self.still_sending_cents(paid) = made(paid).select { _1.refund.status == "sent" }.sum(&:amount_cents)

    # Staff marked this refund as settled. If they gave it back at Airwallex, the payment's other refunds count it from now
    # on, or none of them could be sent again. Never more than Airwallex shows, nor than this refund: anything above it was
    # given back for another one. Nothing is counted while Airwallex can't be asked, so the others then wait for staff.
    def self.count_settled(refund)
      return unless Payments.on?

      shown = cents(refund.paid)
      refund.paid.card_refunds.where(settled_at: nil).or(refund.paid.card_refunds.where(id: refund.id))
            .update_all([ "by_hand_cents = GREATEST(by_hand_cents, LEAST(?, by_hand_cents + ?))", shown, refund.amount_cents ])
    rescue Unavailable
      nil
    end

    def self.made(paid)
      made = Payments.gateway.refunds_of(paid.intent_id).reject { _1.refund.status == "failed" }
      # compact: one of ours whose answer was lost has no airwallex_id, and one made in the web app has no request_id.
      ours = CardRefund.where(airwallex_id: made.map { _1.refund.id }).or(CardRefund.where(request_id: made.filter_map(&:request_id)))
                       .pluck(:airwallex_id, :request_id).flatten.compact
      made.reject { ours.include?(_1.refund.id) || ours.include?(_1.request_id) }
    end
    private_class_method :made
  end
end
