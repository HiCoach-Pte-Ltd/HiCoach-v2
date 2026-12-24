module PromoCodes
  # What a code takes off a price, in whole cents (spec, "Promo codes", rule 1). The one place it is worked
  # out. A percentage's part of a cent is dropped, so the discount is never more than the percentage; an
  # amount takes off no more than the price. One of HiCoach's codes takes off no more than most.
  module Price
    # code: nil takes nothing off. most: what the lesson keeps as the most (promo_most_cents), nil for no limit; a
    # price asked about before anything is booked has today's.
    def self.off_cents(code, price_cents, most: HICOACH_MOST_CENTS)
      raise ArgumentError, "a price is whole cents, 0 or more" unless price_cents.is_a?(Integer) && price_cents >= 0
      return 0 unless code

      off = code.percent_off ? price_cents * code.percent_off / 100 : code.amount_off_cents
      [ off, price_cents, (most if code.hicoach?) ].compact.min
    end

    def self.after_cents(code, price_cents, most: HICOACH_MOST_CENTS) = price_cents - off_cents(code, price_cents, most: most)

    # Whether the most is why the code takes off what it does.
    def self.limited?(code, price_cents, most: HICOACH_MOST_CENTS)
      code.present? && off_cents(code, price_cents, most: most) < off_cents(code, price_cents, most: nil)
    end

    # What a week of a weekly lesson costs before its lesson is made: the code comes off while its weeks last.
    # The code goes by the week's usual start; the rate by rate_at, the start the lesson would really have.
    # coach: what the coach's earning is worked out on, so one of HiCoach's codes takes nothing off (rule 8).
    def self.week_cents(series, usual_starts_at, minutes, rate_at: usual_starts_at, coach: false)
      code = coach ? series.coach_promo_code_for(usual_starts_at) : series.promo_code_for(usual_starts_at)
      after_cents(code, Lesson.price_cents_for(series.rate_for(rate_at), minutes), most: series.promo_most_cents)
    end
  end
end
