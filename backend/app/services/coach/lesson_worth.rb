module Coach
  # What a whole lesson pays the coach, after HiCoach's fee, in cents: the credit it holds at what an
  # hour of it is worth to the coach, and the card for the rest with its distance charge, with what HiCoach
  # adds for one of its own codes (spec, "What a lost lesson is worth").
  class LessonWorth
    def initialize(lessons)
      @ids = lessons.map(&:id)
    end

    def cents(lesson)
      uses = credit_uses.fetch(lesson.id, [])
      credit = uses.sum { credit_cents(_1, lesson) }
      minutes = [ uses.sum(&:minutes), lesson.duration_minutes ].min
      credit + Lessons::Payment.new(lesson, now: Time.current, credit: minutes).coach_receives_cents
    end

    private

    # All of a purchase used at once brings all of its money, with the cents an hour's rounding leaves (Packages::Earn).
    def credit_cents(use, lesson)
      purchase = use.credit_batch.package_purchase
      worth = purchase&.minutes == use.minutes ? purchase.coach_cents : hour_cents(use.credit_batch, lesson) * use.minutes / 60
      # The lesson that money was taken for has HiCoach's part for the code in its own payment.
      return worth unless purchase&.hicoach_adds_cents.to_i.positive? && purchase.card_payment.lesson_id != lesson.id

      worth + ::PromoCodes::HicoachPays.credit_share(purchase, use.minutes)
    end

    # What an hour of the credit is worth to the coach: a package's price after the fee over its
    # hours; for credit given back for an earlier lesson, what an hour of that lesson paid.
    def hour_cents(batch, lesson)
      return batch.package_purchase.hour_cents if batch.package_purchase

      from = batch.lesson || lesson
      from.fee.coach_receives_cents(from.price_cents) * 60 / from.duration_minutes
    end

    def credit_uses
      @credit_uses ||= CreditUse.where(lesson_id: @ids).includes(credit_batch: [ :package_purchase, :lesson ]).group_by(&:lesson_id)
    end
  end
end
