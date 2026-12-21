module PromoCodes
  # What a code takes off a price, in whole cents (spec, "Promo codes", rule 1). The one place it is worked
  # out. A percentage's part of a cent is dropped, so the discount is never more than the percentage; an
  # amount takes off no more than the price.
  module Price
    def self.off_cents(code, price_cents)
      raise ArgumentError, "a price is whole cents, 0 or more" unless price_cents.is_a?(Integer) && price_cents >= 0

      off = code.percent_off ? price_cents * code.percent_off / 100 : code.amount_off_cents
      [ off, price_cents ].min
    end

    def self.after_cents(code, price_cents) = price_cents - off_cents(code, price_cents)
  end
end
