module Payments
  # The lessons nobody pays for because staff had stopped the cards (Paused). A lesson whose payer has no card is cancelled
  # at its deadline (PlaceHold.deadline), but that job stood still, so it went ahead, or was cancelled late. Nothing is
  # charged or owed for it and the coach earns nothing: whether the student owes it waits for Joshua (M239). Until then
  # staff are told of each (MoneyWatchJob). A place in a group class is recorded as owed (Unpaid.record_class).
  module WithoutCard
    LOOKS_BACK = 30.days
    # A lesson that starts just after the cards go on again can begin before the first run looks at it.
    FIRST_RUN_WITHIN = 10.minutes

    # Whether staff had stopped the cards when this lesson started: then CardChargesJob doesn't take it for one the jobs
    # missed because they were off, which is owed (M163).
    def self.stopped_at_start?(lesson)
      Pause.where(cards_stopped: true, started_at: ..lesson.starts_at)
           .where("ended_at IS NULL OR ended_at >= ?", lesson.starts_at - FIRST_RUN_WITHIN).exists?
    end

    def self.lessons(now:)
      Pause.where(cards_stopped: true).where("ended_at IS NULL OR ended_at > ?", now - LOOKS_BACK).flat_map do |pause|
        during = pause.started_at..(pause.ended_at ? pause.ended_at + FIRST_RUN_WITHIN : now)
        late = Cancellations::Rules.chargeable.where(cancelled_at: during)
        Lesson.where(status: "completed", starts_at: during).or(Lesson.where(status: "cancelled", id: late.select(:lesson_id)))
              .where.not(payer_id: nil).where.missing(:unpaid_charge)
              .where.not(id: CardPayment.for_lessons.where(status: "charged").select(:lesson_id))
              .where.not(id: Charge.cancellations_owed.select(:id)).where.not(id: over_in_old_app.select(:id))
              .includes(:payer, :cancellation).select { nobody_pays?(_1, now) }
      end.uniq
    end

    # Those that came from the old app when they were over already: they were that app's to be paid for.
    def self.over_in_old_app
      moved = V1Import.where(v2_table: "lessons").where("v1_imports.v2_id = lessons.id")
      Lesson.left_outer_joins(:cancellation).where(moved.where("v1_imports.created_at > COALESCE(cancellations.cancelled_at, lessons.starts_at)").arel.exists)
    end
    private_class_method :over_in_old_app

    # Not one paid by credit, or one the jobs leave alone at any time.
    def self.nobody_pays?(lesson, now)
      !PlaceHold.left_alone?(lesson) && (lesson.cancellation.nil? || lesson.cancellation.charged?) &&
        Lessons::Payment.new(lesson, now: now).card_cents.positive?
    end
    private_class_method :nobody_pays?
  end
end
