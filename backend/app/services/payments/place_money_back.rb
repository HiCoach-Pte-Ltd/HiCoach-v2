module Payments
  # Money Airwallex took for a place in a group class where HiCoach asked it only to hold it (LeftOverPayment): once
  # the place has nothing to pay, all of it goes back to the card (Joshua, M127). A class has no credit to give back, as a
  # lesson does (TakenEarly).
  #
  # - The place or the class was cancelled, by anyone, or the place was given up. Not a place cancelled late: this money
  #   pays for that once the class is over (Sync), and only goes back if something else has paid.
  # - It was disputed, and what was owed for the place was paid another way meanwhile (ReleaseHold).
  # - The place was given up and taken again since, or by the child's other parent (CardPayment#left_to_staff!): it is paid
  #   for anew, and this was for the time before.
  # - The class is over and the place costs nothing: the coach didn't show up, or weather stopped it before it began.
  #
  # So does what a charge took for a lesson though its answer was lost, once the lesson was cancelled free (M240): the coach
  # didn't show up, say.
  #
  # Not while the student's bank is dealing with the payment, or once it took it back: it could go back twice. Nor while its
  # payer still owes for that place: the money pays that (Sync), and only what is over is left. Staff have it on the Unpaid
  # page until then.
  module PlaceMoneyBack
    # Why such money is on staff's list: DISPUTED when HiCoach first heard of it with its dispute.
    REASONS = [ LeftOverPayment::ONLY_HELD, LeftOverPayment::DISPUTED ].freeze

    # Every 5 minutes (ClassPaymentsJob). CardRefundsJob sends the refunds.
    def self.call(now:)
      open = LeftOverPayment.open.joins(:card_payment)
      waiting = open.where(why: REASONS).merge(CardPayment.for_classes)
      sent = waiting.includes(card_payment: { group_class_place: %i[group_class no_show_report unpaid_charge card_payments] }).to_a.count { give_back(_1, now) }
      sent += open.where(why: LeftOverPayment::ASKED_FOR).merge(CardPayment.for_lessons).to_a.count { give_back(_1, now) }
      CardRefundsJob.perform_later if sent.positive?
    end

    def self.give_back(left, now)
      payment = left.card_payment
      return unless payment.status == "released" || (payment.group_class_place && nothing_to_pay?(payment.group_class_place, now))

      payment.with_lock do
        # Charged: once the bank had decided, it paid what was owed for the place, a late cancellation say (Sync).
        # Or it pays for it after all (StillHere).
        next if %w[charged held].include?(payment.status) || left.lock!.settled? || left.card_refund_id || payment.with_the_bank? || owed?(payment)

        left.update!(card_refund: payment.card_refunds.create!(amount_cents: left.still_cents))
        payment.update!(status: "returned", charged_cents: left.amount_cents, settled_at: now)
      end
    end
    private_class_method :give_back

    def self.owed?(payment)
      return !Credits::Settle.gone_back?(payment.lesson.reload) if payment.lesson_id

      UnpaidCharge.owing.exists?(group_class_place_id: payment.group_class_place_id, payer_id: payment.payer_id)
    end
    private_class_method :owed?

    def self.nothing_to_pay?(place, now)
      return true if place.unpaid_charge&.paid? || place.card_payments.any? { _1.status == "charged" }
      # Still being joined: the class it is for is ahead.
      return false if %w[paying giving].include?(place.status) && place.group_class.status == "open"

      !place.to_pay? || (place.group_class.ends_at <= now && GroupClasses::Price.place_cents(place).zero?)
    end
    private_class_method :nothing_to_pay?

    # For a student whose place was cancelled: "The S$60 already taken from your card goes back to it", "went back" once it
    # has. Nil with none, once staff settled it another way, and for what went back when they had given up the same place once before. Only their own card's: a child's place can be
    # the other parent's by now.
    def self.line(places, user)
      left = LeftOverPayment.where(settled_at: nil, why: REASONS,
                                   card_payments: { group_class_place_id: places.map(&:id), payer_id: user.id })
                            .includes(:card_refund, card_payment: [ :card_disputes, { group_class_place: :group_class } ])
      left = left.reject { _1.card_payment.with_the_bank? || _1.card_refund&.settled_by_hand? || before_this?(_1) || pays_late?(_1.card_payment) }
      kept = kept_cents(places, user)
      cents = left.sum(&:still_cents) + kept
      gone = kept.zero? && left.all? { _1.card_refund&.done? }
      "The #{Copy.money(cents)} already taken from your card #{gone ? 'went' : 'goes'} back to it." if cents.positive?
    end

    # The same for a lesson that was cancelled free. whose: "your", or "Lisa's" for the other parent.
    def self.lesson_line(lesson, whose: "your")
      left = lesson.card_payments.filter_map { _1.left_over_payment if _1.payer_id == lesson.payer_id && !_1.with_the_bank? }
                   .find { _1.why == LeftOverPayment::ASKED_FOR && !_1.settled? && !_1.card_refund&.settled_by_hand? }
      return if left.nil? || !Credits::Settle.gone_back?(lesson)

      "The #{Copy.money(left.still_cents)} already taken from #{whose} card #{left.card_refund&.done? ? 'went' : 'goes'} back to it."
    end

    # Whether nothing was, is or stays paid for a place given up: not late, not in a month paid for, and with no money
    # going back to the card or with the bank. Whether it isn't known yet is CardPayment.still_checking?.
    def self.nothing_paid?(place)
      !place.monthly && place.late_charge_cents.nil? && place.card_payments.none?(&:with_the_bank?) && line([ place ], place.payer).nil?
    end

    # What the place kept to be paid from (TakenEarly.keeps?), when it has nothing to pay any more and the job hasn't run since.
    def self.kept_cents(places, user)
      CardPayment.where(group_class_place_id: places.map(&:id), payer_id: user.id, status: "held").where.not(taken_early_at: nil)
                 .includes(:card_disputes, group_class_place: :group_class)
                 .select { _1.group_class_place.nothing_to_pay? && !_1.with_the_bank? }.sum(&:charged_cents)
    end
    private_class_method :kept_cents

    # Cancelled late: it pays for that at the end of the class, or what is owed for it by then.
    def self.pays_late?(payment) = payment.status == "released" ? owed?(payment) : payment.group_class_place.to_pay?
    private_class_method :pays_late?

    def self.before_this?(left)
      place = left.card_payment.group_class_place
      over = place.cancelled_at || place.group_class.cancelled_at
      left.card_refund.present? && over.present? && left.card_refund.created_at < over
    end
    private_class_method :before_this?
  end
end
