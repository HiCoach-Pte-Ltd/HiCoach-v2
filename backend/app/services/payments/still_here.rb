module Payments
  # Money that was to go back to the card because the lesson or the place in a class had nothing to pay, and that HiCoach
  # still has when it turns out that it is to be paid after all: HiCoach decided for the coach (Disagreements::ChargeAfterAll).
  # It then pays, and nothing is charged again (M240, second part). From there it is money taken early (TakenEarly): the
  # coach earns the price from it, and what is more than the price is left over as always.
  #
  # Still here: its refund hasn't been made, or it failed for good. One that is on its way isn't: the card pays as usual, and
  # the student gets the first money back. When that refund fails later, the money pays if the lesson or place still waits
  # for its payment (call); once the card has paid, staff send it again.
  #
  # shortcut: a refund that is decided but not with Airwallex yet counts as on its way, because a try whose answer was
  # lost looks the same. Keep when Airwallex was first asked if that window of some seconds matters.
  module StillHere
    # Where such a payment stands: also at the approval it was taken by, until PlaceMoneyBack has seen it.
    STATUSES = %w[starting needs_action released returned].freeze
    WHY = (PlaceMoneyBack::REASONS + [ LeftOverPayment::ASKED_FOR ]).freeze

    # Of the lesson's or place's payer, as HiCoach knows it; nil for none. payments: its payments, when they are read already.
    def self.payment(subject, payments = CardPayment.about(subject).to_a)
      payments.find { _1.payer_id == subject.payer_id && here?(_1) }
    end

    def self.here?(payment)
      left = payment.left_over_payment
      return false unless left && STATUSES.include?(payment.status) && WHY.include?(left.why) && !left.given_by_hand?
      return false if payment.with_the_bank? || payment.card_disputes.any? { _1.refunded_cents.positive? }

      refund = left.card_refund
      refund.nil? || (!refund.settled_by_hand? && !refund.back_by_hand? && (refund.refused? || refund.due_after_bank?))
    end

    # The payment, which now waits to pay (Charge takes it at its next run); nil when there is none, or when Airwallex shows
    # that money of it went back already. Raises Unavailable when Airwallex can't be asked: nothing has changed then.
    def self.use(subject, now:)
      payments = CardPayment.about(subject).to_a
      return unless (waits = payment(subject, payments))

      # A lesson or place has one open payment at a time. One that holds money is about to pay.
      open = (payments - [ waits ]).select { CardPayment::OPEN_STATUSES.include?(_1.status) }
      return if open.any?(&:held?)

      open.each { ReleaseHold.new(_1, now: now, set_aside: true).call }
      CoachLock.with(subject.coach_profile) do
        now_there = CardPayment.uncached { CardPayment.about(subject).to_a }
        payment = payment(subject, now_there) or next
        next if now_there.any? { _1.status == "charged" || _1.held? }

        payment.with_lock do
          left = payment.left_over_payment&.lock!
          refund = left&.card_refund&.lock!
          next unless here?(payment) && nothing_went_back?(payment)

          left.destroy!
          refund&.update!(status: "dropped")
          payment.update!(status: "held", settled_at: nil, taken_early_at: left.taken_at || left.created_at, charged_cents: left.amount_cents)
          payment
        end
      end
    end

    # Every 5 minutes (ClassPaymentsJob, before it charges): a refund that has failed since, for a lesson or place that still
    # waits for its payment.
    def self.call(now:)
      failed = LeftOverPayment.where(settled_at: nil, why: WHY).joins(:card_refund).merge(CardRefund.waiting_for_staff)
      failed.includes(card_payment: [ :lesson, :group_class_place ]).find_each do |left|
        subject = left.card_payment.subject
        use(subject, now: now) if to_be_paid?(subject)
      rescue Unavailable => e
        Rails.logger.warn("Payments::StillHere: #{left.id} left for the next run: #{e.message}")
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { money_not_used: "LeftOverPayment #{left.id}" })
      end
    end

    def self.to_be_paid?(subject)
      owed = subject.unpaid_charge
      return !owed.paid? && owed.payer_id == subject.payer_id if owed
      return false if subject.card_payments.any? { _1.status == "charged" }

      subject.is_a?(Lesson) ? subject.status == "confirmed" : subject.charged_after_all?
    end

    # Somebody can have given it back in Airwallex's web app.
    def self.nothing_went_back?(payment) = Payments.gateway.refunds_of(payment.intent_id).all? { _1.refund.status == "failed" }
    private_class_method :to_be_paid?, :nothing_went_back?
  end
end
