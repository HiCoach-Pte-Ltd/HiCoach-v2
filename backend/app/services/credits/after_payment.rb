module Credits
  # Credit for weather comes once the lesson it is for is paid (Joshua, M145): the rules give it because
  # the card is still charged, so a lesson whose card said no gives none until the money comes.
  #
  # - Not paid: what the card should have paid is owed (UnpaidCharge), whether or not HiCoach has paid the coach
  #   meanwhile. Or it isn't yet, but no money is held any more for a lesson that will be charged: its hold was lost
  #   close to it (LostHold), it came from the old app with no time for one (Payments::CardGrace), or it was cancelled
  #   while staff had stopped the cards (Payments::WithoutCard; waits for Joshua, M251).
  # - Paid: by card, outside the app as staff mark it, or with a renewed package's credit. The credit is added then,
  #   once, and lasts 52 weeks from that day.
  # - Credit given while the money was held, before the card failed after all, is taken back, but not what booked
  #   lessons have taken of it: they may be too close for their own card to be held (Settle#grant). When such a lesson
  #   is cancelled and gives it up, it is taken back then (Settle#call). When that lesson has weather of its own, its
  #   credit waits for the same money (owing).
  #
  # Two lessons can pay for each other: the first is stopped by weather, its credit goes to the next one, and that is called
  # off for weather while the first is still on. So whatever follows the credit looks at each lesson once (seen).
  #
  # Settle works it out from these records each time it runs; follow runs it when one of them changes.
  module AfterPayment
    # The lesson whose missing money this one's credit waits for: itself, or one whose weather credit pays for it. Nil when
    # nothing is missing.
    def self.owing(lesson, now:, seen: Set.new)
      return unless seen.add?(lesson.id)
      return lesson if own_money_missing?(lesson, now: now)

      lent_by(lesson).each { |lender| owing(lender, now: now, seen: seen)&.then { return _1 } }
      nil
    end

    def self.unpaid?(lesson, now:) = !owing(lesson, now: now).nil?

    # " once the lesson is paid", or " once the lesson on Tue 15 Dec is paid" when it waits for another one. Nil when it doesn't wait.
    def self.once_paid(lesson, now:)
      missing = owing(lesson, now: now) or return
      " once the lesson #{"on #{Copy.day(missing.starts_at)} " if missing.id != lesson.id}is paid"
    end

    # When the last of the money that was owed for it came, or nil.
    def self.paid_at(lesson, seen: Set.new)
      return unless seen.add?(lesson.id)

      [ UnpaidCharge.where(lesson_id: lesson.id).pick(:paid_at), *lent_by(lesson).map { paid_at(_1, seen: seen) } ].compact.max
    end

    # The lessons whose weather credit this one holds or has used.
    def self.lent_by(lesson)
      Lesson.where(id: CreditBatch.where(source: "weather", id: CreditUse.where(lesson_id: lesson.id, status: %w[reserved used]).select(:credit_batch_id)).select(:lesson_id))
    end

    def self.own_money_missing?(lesson, now:)
      owed = UnpaidCharge.find_by(lesson_id: lesson.id)
      return !owed.paid? if owed
      return false if CardPayment.exists?(lesson_id: lesson.id, status: %w[held charged])

      (LostHold.exists?(lesson_id: lesson.id) || Payments::CardGrace.paid_at_once?(lesson) || Payments::WithoutCard.cancelled?(lesson)) &&
        Lessons::Payment.new(lesson, now: now).card_cents.positive?
    end

    # The minutes of weather credit that wait for the lesson's payment; 0 when none do.
    def self.waiting_minutes(lesson, now:)
      minutes = weather_minutes(lesson)
      return 0 unless minutes.positive? && unpaid?(lesson, now: now)

      [ minutes - CreditBatch.where(lesson_id: lesson.id, source: "weather").sum(:minutes), 0 ].max
    end

    # What isn't paid of the lesson, in cents, while credit waits for it.
    def self.owed_cents(lesson, now:)
      lesson = owing(lesson, now: now) || lesson
      UnpaidCharge.owing.where(lesson_id: lesson.id).pick(:amount_cents) || Lessons::Payment.new(lesson, now: now).card_cents
    end

    # A lesson's money came, or didn't: its weather credit is settled again once that is saved, and never makes the
    # money's own record fail. One that fails is reported, and WeatherCreditJob tries it again.
    def self.follow(lesson_id)
      return if lesson_id.nil?

      ActiveRecord.after_all_transactions_commit do
        settle(lesson_id)
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { weather_credit_not_settled: lesson_id })
        WeatherCreditJob.perform_later(lesson_id)
      end
    end

    # Under the coach's lock, so no lesson being booked takes the credit as it is taken back. Then the lessons that
    # used it, whose own weather credit waits for the same money.
    def self.settle(lesson_id, seen: Set.new)
      return unless seen.add?(lesson_id)

      lesson = Lesson.find_by(id: lesson_id)
      return if lesson.nil? || weather_minutes(lesson).zero?

      CoachLock.with(lesson.coach_profile) do
        Settle.new(lesson.reload, now: Time.current).call
        batches = CreditBatch.where(lesson_id: lesson.id, source: "weather")
        CreditUse.where(credit_batch: batches, status: %w[reserved used]).pluck(:lesson_id).each { settle(_1, seen: seen) }
      end
    end

    def self.weather_minutes(lesson) = [ lesson.cancellation, lesson.weather_report ].compact.sum(&:rules_credit_back_minutes)
    private_class_method :weather_minutes, :lent_by, :own_money_missing?
  end
end
