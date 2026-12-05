# HiCoach's fee on a payment: 3.4% rounded down to the cent (the coach's favour), plus S$1.
# Integer cents only. The one place this rule lives.
module Fees
  PERCENT_PER_THOUSAND = 34
  FLAT_CENTS = 100

  def self.fee_cents(payment_cents)
    payment_cents * PERCENT_PER_THOUSAND / 1000 + FLAT_CENTS
  end

  def self.coach_receives_cents(payment_cents)
    payment_cents - fee_cents(payment_cents)
  end
end
