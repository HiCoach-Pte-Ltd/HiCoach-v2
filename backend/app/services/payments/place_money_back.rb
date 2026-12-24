module Payments
  # Money Airwallex took for a place in a group class where HiCoach asked it only to hold it (LeftOverPayment): once
  # the place has nothing to pay, all of it goes back to the card (Joshua, M127). A class has no credit to give back, as a
  # lesson does (TakenEarly).
  #
  # - The place or the class was cancelled, by anyone, or the place was given up. A place cancelled late is still
  #   charged for, from its hold (GroupClasses::Settle), so this money was on top of it.
  # - It was disputed, and what was owed for the place was paid another way meanwhile (ReleaseHold).
  # - The place was given up and taken again since, or by the child's other parent (CardPayment#left_to_staff!): it is paid
  #   for anew, and this was for the time before.
  # - The class is over and the place costs nothing: the coach didn't show up, or weather stopped it before it began.
  #
  # Not while the student's bank is dealing with the payment, or once it took it back: it could go back twice. Nor while its
  # payer still owes for that place: the money pays that (Sync), and only what is over is left. Staff have it on the Unpaid
  # page until then.
  module PlaceMoneyBack
    # Every 5 minutes (ClassPaymentsJob). CardRefundsJob sends the refunds.
    def self.call(now:)
      waiting = LeftOverPayment.open.where(why: LeftOverPayment::ONLY_HELD).joins(:card_payment).merge(CardPayment.for_classes)
      sent = waiting.includes(card_payment: { group_class_place: %i[group_class no_show_report] }).to_a.count { give_back(_1, now) }
      CardRefundsJob.perform_later if sent.positive?
    end

    def self.give_back(left, now)
      payment = left.card_payment
      return unless payment.status == "released" || nothing_to_pay?(payment.group_class_place)

      payment.with_lock do
        # Charged: once the bank had decided, it paid what was owed for the place, a late cancellation say (Sync).
        next if payment.status == "charged" || left.lock!.settled? || left.card_refund_id || payment.with_the_bank? || owed?(payment)

        left.update!(card_refund: payment.card_refunds.create!(amount_cents: left.amount_cents))
        payment.update!(status: "returned", charged_cents: left.amount_cents, settled_at: now)
      end
    end
    private_class_method :give_back

    def self.owed?(payment) = UnpaidCharge.owing.exists?(group_class_place_id: payment.group_class_place_id, payer_id: payment.payer_id)
    private_class_method :owed?

    def self.nothing_to_pay?(place)
      group_class = place.group_class
      place.status == "cancelled" || group_class.status == "cancelled" ||
        (group_class.settled_at.present? && GroupClasses::Price.place_cents(place).zero?)
    end
    private_class_method :nothing_to_pay?

    # For a student whose place was cancelled: "The S$60 already taken from your card goes back to it." Nil with none, and
    # for what went back when they had given up the same place once before. Only their own card's: a child's place can be
    # the other parent's by now.
    def self.line(places, user)
      left = LeftOverPayment.where(settled_at: nil, why: LeftOverPayment::ONLY_HELD,
                                   card_payments: { group_class_place_id: places.map(&:id), payer_id: user.id })
                            .includes(:card_refund, card_payment: [ :card_disputes, { group_class_place: :group_class } ])
      cents = left.reject { _1.card_payment.with_the_bank? || before_this?(_1) }.sum(&:amount_cents)
      "The #{Copy.money(cents)} already taken from your card goes back to it." if cents.positive?
    end

    def self.before_this?(left)
      place = left.card_payment.group_class_place
      over = place.cancelled_at || place.group_class.cancelled_at
      left.card_refund.present? && over.present? && left.card_refund.created_at < over
    end
    private_class_method :before_this?
  end
end
