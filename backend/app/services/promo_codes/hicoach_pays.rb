module PromoCodes
  # HiCoach's part of a lesson booked with one of HiCoach's own codes (spec, "Promo codes", rules 8, 10 and
  # 17): the coach gets what the price before the code brings after the fee, so what the code took off the
  # coach's earning goes into the coach's wallet, paid by HiCoach. Recorded once, as a coach earning with the
  # source promo_code, when the lesson is completed or its cancellation is charged, whether or not the
  # student's own card has paid its part yet. Only while payments are on, as every other earning.
  # A renewed package that pays the lesson afterwards leaves the code less to take off: the difference comes
  # off the wallet again, with the source promo_code_returned (Packages::PayOwed).
  module HicoachPays
    SOURCES = %w[promo_code promo_code_returned].freeze

    def self.settle(lesson, now: Time.current)
      return unless Payments.on? && lesson.promo_code_id && lesson.promo_code.hicoach?

      cancelled = lesson.status == "cancelled"
      return unless lesson.status == "completed" || (cancelled && Cancellation.find_by(lesson_id: lesson.id)&.charged?)

      cents = Lessons::Payment.new(lesson, now: now).hicoach_pays_cents(no_trip: cancelled)
      return unless cents.positive? && !CoachEarning.exists?(lesson_id: lesson.id, source: "promo_code")

      CoachEarning.transaction(requires_new: true) do
        CoachEarning.create!(coach_profile: lesson.coach_profile, lesson: lesson, source: "promo_code", amount_cents: cents, earned_at: now)
      end
    rescue ActiveRecord::RecordNotUnique
      nil
    end

    # What HiCoach has paid the coach for the lesson's code; 0 when nothing.
    def self.paid_cents(lesson) = CoachEarning.where(lesson_id: lesson.id, source: SOURCES).sum(:amount_cents)

    # Brings HiCoach's part down to what the lesson's card part leaves of it now. The row it was paid with stays:
    # it can be in a withdrawal already. Call it inside CoachLock, after the coach has the credit's own money.
    def self.lower(lesson, now:)
      paid = paid_cents(lesson)
      return unless paid.positive?

      over = paid - Lessons::Payment.new(lesson, now: now).hicoach_pays_cents(no_trip: lesson.status == "cancelled")
      return unless over.positive?

      CoachEarning.create!(coach_profile: lesson.coach_profile, lesson: lesson, source: "promo_code_returned", amount_cents: -over, earned_at: now)
      Payments::Chargeback.recover(lesson.coach_profile, now)
    end
  end
end
