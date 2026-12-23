module Payments
  # What went back to the card at Airwallex that HiCoach didn't send: a refund somebody made in Airwallex's web app. The
  # student would get it twice if HiCoach sent it too, so staff are offered only the rest (Disagreements::Decide), and
  # Airwallex is asked again before a refund goes (SendRefund). Whether Airwallex lists every refund made in its web app
  # isn't known yet, so the page also tells staff to look there.
  module RefundedByHand
    # paid: what the payment was for (CardRefund#paid). since: only what went back from then on. Money that paid for nothing
    # (LeftOverPayment) is given back there as well, and is no part of the lesson's. Raises Unavailable when Airwallex can't be asked.
    def self.cents(paid, since: nil)
      made = Payments.gateway.refunds_of(paid.intent_id).reject { _1.refund.status == "failed" }
      ours = CardRefund.where(airwallex_id: made.map { _1.refund.id }).or(CardRefund.where(request_id: made.filter_map(&:request_id))).pluck(:airwallex_id, :request_id).flatten
      made = made.reject { ours.include?(_1.refund.id) || ours.include?(_1.request_id) }
      left_over = paid.is_a?(CardPayment) ? paid.left_over_payment&.amount_cents.to_i : 0
      counted = ->(refunds) { [ refunds.sum(&:amount_cents) - left_over, 0 ].max }
      counted[made] - (since ? counted[made.select { _1.made_at && _1.made_at < since }] : 0)
    end
  end
end
