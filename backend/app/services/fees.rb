# What a payment costs and what the coach receives. Integer cents only. The one place these rules live.
#
# Two fees (Decided by Joshua, 11 Dec 2026; spec, "Fees and payments"):
# - any payment: 3.6% rounded up to the cent, plus S$1;
# - a package purchase, and a month of a weekly class paid monthly: 3.6% rounded up to the cent, plus
#   S$0.50, plus S$0.50 for each hour in it.
#
# Every method takes the amount due in cents (0 or more):
# - S$0 due: nothing is charged, so there is no fee (a lesson fully covered by credits or a 100% promo code).
# - 1 to 103 cents due: the charge is raised to the S$1.04 minimum, so the fee on a payment is never
#   larger than the charge. At S$1.04 it is all of it.
# A package has its own lowest price (package_minimum_cents), so its fee is never more than its price.
module Fees
  PERCENT_PER_THOUSAND = 36
  FLAT_CENTS = 100
  PACKAGE_FLAT_CENTS = 50
  PACKAGE_HOUR_CENTS = 50
  MINIMUM_CHARGE_CENTS = 104
  # The rules in words, for the screens where a coach sets a price.
  RULE = "3.6% + S$1".freeze
  PACKAGE_RULE = "3.6% + S$0.50 + S$0.50 an hour".freeze

  # What the payer is actually charged.
  def self.charge_cents(amount_due_cents)
    check!(amount_due_cents)
    return 0 if amount_due_cents.zero?

    [ amount_due_cents, MINIMUM_CHARGE_CENTS ].max
  end

  # HiCoach's fee, taken from the coach's payout: 3.6% rounded up to the cent (Decided 6 Dec 2026, so
  # HiCoach's revenue is never below what the rate predicts), plus S$1.
  def self.fee_cents(amount_due_cents)
    charge = charge_cents(amount_due_cents)
    return 0 if charge.zero?

    percent_cents(charge) + FLAT_CENTS
  end

  def self.coach_receives_cents(amount_due_cents)
    charge_cents(amount_due_cents) - fee_cents(amount_due_cents)
  end

  # HiCoach's fee on a package of this many hours bought for this price. Nothing paid, no fee.
  def self.package_fee_cents(price_cents, hours)
    check!(price_cents)
    check_hours!(hours)
    return 0 if price_cents.zero?

    percent_cents(price_cents) + PACKAGE_FLAT_CENTS + PACKAGE_HOUR_CENTS * hours
  end

  def self.package_coach_receives_cents(price_cents, hours)
    price_cents - package_fee_cents(price_cents, hours)
  end

  # HiCoach's fee on a month of a weekly class: a package's, for the minutes of the classes it pays
  # for. Part of an hour costs that part of S$0.50, rounded up to the cent.
  def self.monthly_fee_cents(price_cents, minutes)
    check!(price_cents)
    raise ArgumentError, "minutes must be a whole number, 1 or more (got #{minutes.inspect})" unless minutes.is_a?(Integer) && minutes >= 1
    return 0 if price_cents.zero?

    percent_cents(price_cents) + PACKAGE_FLAT_CENTS + (PACKAGE_HOUR_CENTS * minutes + 59) / 60
  end

  def self.monthly_coach_receives_cents(price_cents, minutes)
    price_cents - monthly_fee_cents(price_cents, minutes)
  end

  # The price to charge to receive at least this much from a month with this many minutes.
  def self.monthly_price_to_receive_cents(wanted_cents, minutes)
    check!(wanted_cents)
    whole_dollars_from(wanted_cents) { monthly_coach_receives_cents(_1, minutes) >= wanted_cents }
  end

  # The lowest price a package of this many hours can have: the smallest one its fee doesn't
  # exceed, so a coach never loses money on a sale. At that price the coach receives S$0.
  def self.package_minimum_cents(hours)
    check_hours!(hours)
    price = PACKAGE_FLAT_CENTS + PACKAGE_HOUR_CENTS * hours
    price += 1 while package_fee_cents(price, hours) > price
    price
  end

  # The price to charge to receive at least this much from one payment, rounded up to the next
  # whole dollar (spec, "Showing the fee where a coach sets a price").
  def self.price_to_receive_cents(wanted_cents)
    check!(wanted_cents)
    whole_dollars_from(wanted_cents) { coach_receives_cents(_1) >= wanted_cents }
  end

  # The same for a whole package of this many hours.
  def self.package_price_to_receive_cents(wanted_cents, hours)
    check!(wanted_cents)
    whole_dollars_from(wanted_cents) { package_coach_receives_cents(_1, hours) >= wanted_cents }
  end

  def self.percent_cents(cents) = (cents * PERCENT_PER_THOUSAND + 999) / 1000
  private_class_method :percent_cents

  # The first whole-dollar price above the amount that the block accepts. The fee grows more slowly
  # than the price, so the search always ends.
  def self.whole_dollars_from(cents)
    price = (cents / 100 + 1) * 100
    price += 100 until yield(price)
    price
  end
  private_class_method :whole_dollars_from

  def self.check!(cents)
    raise ArgumentError, "amount must be a whole number of cents, 0 or more (got #{cents.inspect})" unless cents.is_a?(Integer) && cents >= 0
  end
  private_class_method :check!

  def self.check_hours!(hours)
    raise ArgumentError, "hours must be a whole number, 1 or more (got #{hours.inspect})" unless hours.is_a?(Integer) && hours >= 1
  end
  private_class_method :check_hours!
end
