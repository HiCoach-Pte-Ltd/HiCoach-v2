module Payments
  # The lessons nobody pays for because staff had stopped the cards (Paused). A lesson whose payer has no card is cancelled
  # at its deadline (PlaceHold.deadline), but that job stood still. When it went ahead it is owed, as when the jobs were off,
  # and so it is when the student cancelled it late or it was called off for weather (cancelled), all once the cards are on
  # again (CardChargesJob; waits for Joshua, M239 and M251). So lessons has only what that leaves: a week its payer was never
  # asked to accept, say. Nothing is charged or owed for those and the coach earns nothing: staff are told of each (MoneyWatchJob). A
  # place in a group class is recorded as owed (Unpaid.record_class).
  module WithoutCard
    LOOKS_BACK = 30.days
    # What JobRun remembers that staff were told of one by.
    TOLD = "not_paid_for".freeze
    # A lesson that starts just after the cards go on again can begin before the first run looks at it.
    FIRST_RUN_WITHIN = 10.minutes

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

    # The lessons students cancelled late in such a stop, which they owe with no card too (waits for Joshua, M239, second
    # part), and those called off for weather in it (M251), whose credit waits until then (Credits::AfterPayment). For whoever would have lost the lesson at its deadline: set up to pay by card, or moved from the old app. Not a
    # week its payer was never asked to accept (never_asked), nor one staff were told nothing is owed for (MoneyWatchJob).
    def self.cancelled(since: Charge::LATE_CHARGE_FOR.ago)
      late = Cancellations::Rules.chargeable.where(cancelled_at: since..)
                                 .where("EXISTS (SELECT 1 FROM pauses WHERE cards_stopped AND cancellations.cancelled_at >= pauses.started_at " \
                                        "AND (pauses.ended_at IS NULL OR cancellations.cancelled_at <= pauses.ended_at + INTERVAL '#{FIRST_RUN_WITHIN.to_i} seconds'))")
      told = JobRun.where("job_runs.name = CAST(? AS text) || lessons.id", "told_#{TOLD}_")
      payers = User.where.not(airwallex_customer_id: nil).or(User.where(id: V1Import.where(v2_table: "users").select(:v2_id)))
      Lesson.where(status: "cancelled", id: late.select(:lesson_id), payer_id: payers.select(:id))
            .where.not(id: never_asked.select(:id)).where.not(id: over_in_old_app.select(:id)).where.not(told.arel.exists)
    end

    # Whether this is one of them, however long ago: past those 30 days nothing is charged for it, and it still isn't paid.
    def self.cancelled?(lesson) = !lesson.cancellation.nil? && cancelled(since: lesson.cancellation.cancelled_at).exists?(lesson.id)

    # Whether staff were asked to decide about it by hand (MoneyWatchJob).
    def self.told?(lesson) = !JobRun.finished_at("told_#{TOLD}_#{lesson.id}").nil?

    # The cancelled weeks of a weekly lesson the coach booked as confirmed that would have gone out as a link to accept
    # (Series::WeekAsLink): their payer had no card when the week was cancelled, or has none now. A card saved only after it
    # isn't charged for a week they never agreed to.
    def self.never_asked
      had_card = PaymentCard.where("payment_cards.user_id = lessons.payer_id AND payment_cards.created_at <= cancellations.cancelled_at " \
                                   "AND (payment_cards.replaced_at IS NULL OR payment_cards.replaced_at > cancellations.cancelled_at)")
      weeks = Lesson.joins(:recurring_series, :cancellation).where.not(recurring_series: { coach_confirmed_at: nil })
      weeks.where.not(had_card.arel.exists).or(weeks.where.not(payer_id: PaymentCard.active.select(:user_id)))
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
