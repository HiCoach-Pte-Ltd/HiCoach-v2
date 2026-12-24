module Payments
  # The lessons nobody pays for because staff had stopped the cards (Paused). A lesson whose payer has no card is cancelled
  # at its deadline (PlaceHold.deadline), but that job stood still. When it went ahead, what the card would have paid is
  # owed, as when a card says no (CardChargesJob; waits for Joshua, M239). When it was cancelled late nothing is charged or
  # owed and the coach earns nothing, and staff are told of it (MoneyWatchJob). A place in a group class is recorded as owed (Unpaid.record_class).
  module WithoutCard
    LOOKS_BACK = 30.days
    # A lesson that starts just after the cards go on again can begin before the first run looks at it.
    FIRST_RUN_WITHIN = 10.minutes

    # Whether this lesson, which has ended, is one of them.
    def self.went_ahead?(lesson, now:)
      Pause.where(cards_stopped: true, started_at: ..lesson.starts_at)
           .where("ended_at IS NULL OR ended_at >= ?", lesson.starts_at - FIRST_RUN_WITHIN).exists? && nobody_pays?(lesson, now)
    end

    def self.lessons(now:)
      Pause.where(cards_stopped: true).where("ended_at IS NULL OR ended_at > ?", now - LOOKS_BACK).flat_map do |pause|
        during = pause.started_at..(pause.ended_at ? pause.ended_at + FIRST_RUN_WITHIN : now)
        late = Cancellations::Rules.chargeable.where(cancelled_at: during)
        Lesson.where(status: "completed", starts_at: during).or(Lesson.where(status: "cancelled", id: late.select(:lesson_id)))
              .where.not(payer_id: nil).where.missing(:unpaid_charge)
              .where.not(id: CardPayment.for_lessons.where(status: "charged").select(:lesson_id))
              .where.not(id: Charge.cancellations_owed.select(:id))
              .includes(:payer, :cancellation).select { nobody_pays?(_1, now) }
      end.uniq
    end

    # Not one paid by credit, or a payer who was never set up to pay by card: the jobs leave those alone at any time.
    def self.nobody_pays?(lesson, now)
      (lesson.payer.airwallex_customer_id || lesson.payer.moved_from_v1?) && (lesson.cancellation.nil? || lesson.cancellation.charged?) &&
        Lessons::Payment.new(lesson, now: now).card_cents.positive?
    end
    private_class_method :nobody_pays?
  end
end
