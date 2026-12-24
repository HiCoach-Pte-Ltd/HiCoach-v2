module PromoCodes
  # HiCoach's part of a lesson booked with one of HiCoach's own codes (spec, "Promo codes", rules 8, 10 and
  # 17): the coach gets what the price before the code brings after the fee, so what the code took off the
  # coach's earning goes into the coach's wallet, paid by HiCoach. Recorded once, as a coach earning with the
  # source promo_code, when the lesson is completed or its cancellation is charged, whether or not the
  # student's own card has paid its part yet. Only while payments are on, as every other earning.
  # A renewed package that pays the lesson afterwards leaves the code less to take off: the difference comes
  # off the wallet again, with the source promo_code_returned (Packages::PayOwed).
  # When the card's part was taken early and the lesson then didn't go ahead, that money is credit, and what the code
  # took off it goes into the wallet as the credit is used for other lessons (for_credit).
  module HicoachPays
    SOURCES = %w[promo_code promo_code_returned].freeze

    def self.settle(lesson, now: Time.current)
      return unless Payments.on? && lesson.promo_code_id && lesson.promo_code.hicoach?

      cancelled = lesson.status == "cancelled"
      return unless lesson.status == "completed" || (cancelled && Cancellation.find_by(lesson_id: lesson.id)&.charged?)

      cents = Lessons::Payment.new(lesson, now: now).hicoach_pays_cents(no_trip: cancelled)
      return unless cents.positive? && !own(lesson).exists?

      CoachEarning.transaction(requires_new: true) do
        CoachEarning.create!(coach_profile: lesson.coach_profile, lesson: lesson, source: "promo_code", amount_cents: cents, earned_at: now)
      end
    rescue ActiveRecord::RecordNotUnique
      nil
    end

    # What HiCoach has paid the coach for the lesson's code; 0 when nothing.
    def self.paid_cents(lesson) = own(lesson).sum(:amount_cents)

    # The entries for the lesson's own code, not for credit it used (for_credit).
    def self.own(lesson) = CoachEarning.where(lesson_id: lesson.id, source: SOURCES, package_purchase_id: nil)
    private_class_method :own

    # What a code of HiCoach's took off the coach's earning in money taken early that is credit now
    # (Payments::TakenEarly.to_credit): `minutes` of the lesson, paid with `cents`. 0 without such a code.
    def self.off_credit_cents(lesson, minutes, cents)
      return 0 unless !lesson.for_class? && lesson.promo_code&.hicoach?

      full = Lesson.price_cents_for(lesson.rate_cents, minutes)
      [ lesson.fee.coach_receives_cents(full) - lesson.fee.coach_receives_cents(cents), 0 ].max
    end

    # A lesson has just used some of that credit: HiCoach adds the share for the minutes used so far, rounded down to the
    # cent, less what it added before, so all of the credit brings all of it. Nothing for credit that ran out, went back
    # to the card or was taken for a dispute: no lesson used it. Nor when the lesson the money was taken for uses it
    # itself (Payments::TakenEarly.split): settle counts both parts. Call it with the purchase locked.
    def self.for_credit(purchase, lesson, now:)
      return unless purchase.hicoach_adds_cents.positive? && lesson.id != purchase.card_payment.lesson_id

      used = CreditUse.where(credit_batch_id: purchase.credit_batch.id, status: "used").where.not(lesson_id: purchase.card_payment.lesson_id).sum(:minutes)
      cents = credit_share(purchase, used) - purchase.coach_earnings.where(source: "promo_code").sum(:amount_cents)
      return unless cents.positive?

      CoachEarning.create!(coach_profile: purchase.coach_profile, lesson: lesson, package_purchase: purchase, source: "promo_code",
                           amount_cents: cents, earned_at: now)
    end

    def self.credit_share(purchase, minutes) = purchase.hicoach_adds_cents * minutes / purchase.minutes

    # { code id => what HiCoach has paid coaches for it so far }, less what came off again (rule 16).
    def self.paid_by_code(code_ids)
      paid = CoachEarning.where(source: SOURCES)
      with_lesson = paid.where(package_purchase_id: nil).joins(:lesson)
      with_credit = paid.joins(package_purchase: { card_payment: :lesson })
      [ with_lesson, with_credit ].map { _1.where(lessons: { promo_code_id: code_ids }).group("lessons.promo_code_id").sum(:amount_cents) }
                                  .reduce { |all, more| all.merge(more) { |_id, a, b| a + b } }
    end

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
