module Credits
  # Credit for weather comes once the lesson it is for is paid (Waits for Joshua, M145): the rules give it because
  # the card is still charged, so a lesson whose card said no gives none until the money comes.
  #
  # - Not paid: what the card should have paid is owed (UnpaidCharge), whether or not HiCoach has paid the coach
  #   meanwhile. Or it isn't yet, but no money is held any more for a lesson that will be charged: its hold was lost
  #   close to it (LostHold), or it came from the old app with no time for one (Payments::CardGrace).
  # - Paid: by card, outside the app as staff mark it, or with a renewed package's credit. The credit is added then,
  #   once, and lasts 52 weeks from that day.
  # - Credit given while the money was held, before the card failed after all, is taken back, but not what booked
  #   lessons have taken of it: they may be too close for their own card to be held (Settle#grant).
  #
  # Settle works it out from these records each time it runs; follow runs it when one of them changes.
  module AfterPayment
    def self.unpaid?(lesson, now:)
      owed = UnpaidCharge.find_by(lesson_id: lesson.id)
      return !owed.paid? if owed
      return false if CardPayment.exists?(lesson_id: lesson.id, status: %w[held charged])

      (LostHold.exists?(lesson_id: lesson.id) || Payments::CardGrace.paid_at_once?(lesson)) &&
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

    # Under the coach's lock, so no lesson being booked takes the credit as it is taken back.
    def self.settle(lesson_id)
      lesson = Lesson.find_by(id: lesson_id)
      return if lesson.nil? || weather_minutes(lesson).zero?

      CoachLock.with(lesson.coach_profile) { Settle.new(lesson.reload, now: Time.current).call }
    end

    def self.weather_minutes(lesson) = [ lesson.cancellation, lesson.weather_report ].compact.sum(&:rules_credit_back_minutes)
    private_class_method :weather_minutes
  end
end
