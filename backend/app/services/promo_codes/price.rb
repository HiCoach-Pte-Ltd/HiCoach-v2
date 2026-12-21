module PromoCodes
  # What a code takes off a price, in whole cents (spec, "Promo codes", rule 1). The one place it is worked
  # out. A percentage's part of a cent is dropped, so the discount is never more than the percentage; an
  # amount takes off no more than the price.
  module Price
    # code: nil takes nothing off.
    def self.off_cents(code, price_cents)
      raise ArgumentError, "a price is whole cents, 0 or more" unless price_cents.is_a?(Integer) && price_cents >= 0
      return 0 unless code

      off = code.percent_off ? price_cents * code.percent_off / 100 : code.amount_off_cents
      [ off, price_cents ].min
    end

    def self.after_cents(code, price_cents) = price_cents - off_cents(code, price_cents)

    # What a week of a weekly lesson costs before its lesson is made: the code comes off while its weeks last.
    # The code goes by the week's usual start; the rate by rate_at, the start the lesson would really have.
    # coach: what the coach's earning is worked out on, so one of HiCoach's codes takes nothing off (rule 8).
    def self.week_cents(series, usual_starts_at, minutes, rate_at: usual_starts_at, coach: false)
      code = coach ? series.coach_promo_code_for(usual_starts_at) : series.promo_code_for(usual_starts_at)
      after_cents(code, Lesson.price_cents_for(series.rate_for(rate_at), minutes))
    end
  end
end
