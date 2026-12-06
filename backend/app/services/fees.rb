# What a payment costs and what the coach receives. Integer cents only. The one place these rules live.
#
# Every method takes the amount due in cents (0 or more):
# - S$0 due: nothing is charged, so there is no fee (a lesson fully covered by credits or a 100% promo code).
# - 1 to 103 cents due: the charge is raised to the S$1.04 minimum, so the fee (S$1 flat plus 3.4%
#   rounded up to the cent, on the charge) is never larger than the charge. At S$1.04 it is all of it.
module Fees
  PERCENT_PER_THOUSAND = 34
  FLAT_CENTS = 100
  MINIMUM_CHARGE_CENTS = 104

  # What the payer is actually charged.
  def self.charge_cents(amount_due_cents)
    check!(amount_due_cents)
    return 0 if amount_due_cents.zero?

    [ amount_due_cents, MINIMUM_CHARGE_CENTS ].max
  end

  # HiCoach's fee, taken from the coach's payout: 3.4% rounded up to the cent (Decided 6 Dec 2026, so
  # HiCoach's revenue is never below what the rate predicts), plus S$1.
  def self.fee_cents(amount_due_cents)
    charge = charge_cents(amount_due_cents)
    return 0 if charge.zero?

    (charge * PERCENT_PER_THOUSAND + 999) / 1000 + FLAT_CENTS
  end

  def self.coach_receives_cents(amount_due_cents)
    charge_cents(amount_due_cents) - fee_cents(amount_due_cents)
  end

  def self.check!(cents)
    raise ArgumentError, "amount must be a whole number of cents, 0 or more (got #{cents.inspect})" unless cents.is_a?(Integer) && cents >= 0
  end
  private_class_method :check!
end
