module Coach
  # What a whole lesson pays the coach, after HiCoach's fee, in cents: the credit it holds at what an
  # hour of it is worth to the coach, and the card for the rest with its distance charge (spec, "What a
  # lost lesson is worth").
  class LessonWorth
    def initialize(lessons)
      @ids = lessons.map(&:id)
    end

    def cents(lesson)
      uses = credit_uses.fetch(lesson.id, [])
      credit = uses.sum { hour_cents(_1.credit_batch, lesson) * _1.minutes / 60 }
      card_minutes = [ lesson.duration_minutes - uses.sum(&:minutes), 0 ].max
      # One of HiCoach's codes takes nothing off what the coach gets (rule 8).
      code = lesson.promo_code unless lesson.promo_code&.hicoach?
      card = ::PromoCodes::Price.after_cents(code, Lesson.price_cents_for(lesson.rate_cents, card_minutes))
      credit + after_fee(card + lesson.surcharge_cents)
    end

    private

    # What an hour of the credit is worth to the coach: a package's price after the fee over its
    # hours; for credit given back for an earlier lesson, what an hour of that lesson paid.
    def hour_cents(batch, lesson)
      return batch.package_purchase.hour_cents if batch.package_purchase

      from = batch.lesson || lesson
      after_fee(from.price_cents) * 60 / from.duration_minutes
    end

    def after_fee(cents) = Fees.coach_receives_cents(cents)

    def credit_uses
      @credit_uses ||= CreditUse.where(lesson_id: @ids).includes(credit_batch: [ :package_purchase, :lesson ]).group_by(&:lesson_id)
    end
  end
end
