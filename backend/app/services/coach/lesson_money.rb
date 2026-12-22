module Coach
  # What a lesson card says about money (spec, "Money on the lesson card", 8 Dec 2026): for a lesson
  # that a card pays for, what the coach receives after HiCoach's fee, "You earn S$76.12", so the
  # coach sees at a glance what the lesson earns. The card's amount stays in card_cents; the line
  # leaves it out (Joshua, 9 Dec 2026) and the lesson's own page shows it.
  #
  # Shown while the lesson is still to be taught or answered (waiting for the coach, waiting for the
  # student, confirmed). A lesson that is over says what happened on the card on its own screen, and here only
  # while the student still owes for it: "S$80 not paid yet".
  # A lesson partly paid with credit names the card's part only; one that credit covers in full has
  # no line yet (the package's progress comes with packages and credits, slice 5).
  #
  # The amounts are the ones the charge will use: Lessons::Payment for the card's part, the lesson's own
  # fee for what the coach receives.
  class LessonMoney
    STATUSES = %w[waiting_for_coach waiting_for_student confirmed].freeze

    # { line:, card_cents:, coach_receives_cents: }, or nil when the card shows no money.
    def self.for(lesson, now: Time.current)
      # A booking that asks for a group class says its own (GroupClasses::AskedFor).
      return nil if lesson.for_class?
      return unpaid(lesson) if STATUSES.exclude?(lesson.status)

      payment = Lessons::Payment.new(lesson, now: now, confirming: lesson.payer)
      card_cents = payment.card_cents
      hicoach_cents = payment.hicoach_pays_cents
      return nil unless card_cents.positive? || hicoach_cents.positive?

      receives_cents = payment.fee.coach_receives_cents(card_cents) + hicoach_cents
      code = payment.promo_code.code if payment.promo_off_cents.positive? && hicoach_cents.zero?
      { line: Copy.card_money_line(receives_cents, code: code, hicoach_cents: hicoach_cents),
        card_cents: card_cents, coach_receives_cents: receives_cents }
    end

    # A weekly request has no lessons yet: what each one a card pays for in full brings, at the fee in
    # force now. The payer's credit may pay for some, and a code of the coach's own takes its part off.
    def self.for_series(series)
      return if series.for_class?

      price = Lesson.price_cents_for(series.rate_for(series.first_starts_at), series.duration_minutes)
      card_cents = series.fee.charge_cents(price + series.surcharge_cents)
      return unless card_cents.positive?

      receives_cents = series.fee.coach_receives_cents(card_cents)
      code = series.promo_code.code if series.promo_code && !series.promo_code.hicoach?
      { line: Copy.weekly_money_line(receives_cents, code: code), card_cents: card_cents, coach_receives_cents: receives_cents }
    end

    # Owed by the student, and by nobody else yet: nil once it is paid, or HiCoach paid the coach meanwhile.
    def self.unpaid(lesson)
      owed = lesson.unpaid_charge
      return if owed.nil? || owed.paid? || owed.covered?

      { line: "#{Copy.money(owed.amount_cents)} not paid yet", card_cents: owed.amount_cents,
        coach_receives_cents: owed.fee.coach_receives_cents(owed.amount_cents) }
    end
    private_class_method :unpaid
  end
end
