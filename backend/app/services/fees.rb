# What a payment costs and what the coach receives. Integer cents only. The one place these rules live.
#
# Two fees (Decided by Joshua, 11 Dec 2026; spec, "Fees and payments"). With the fee HiCoach started with:
# - any payment: 3.6% rounded up to the cent, plus S$1;
# - a package purchase, and a month of a weekly class paid monthly: 3.6% rounded up to the cent, plus
#   S$0.50, plus S$0.50 for each hour in it.
#
# The four numbers can change (Joshua, 21 Dec 2026; spec, "Changing the fee"). Each Fee row is the fee from
# one day on, and a change never reaches what was booked before it:
# - a lesson, a group class and a package purchase each keep the fee in force when they were made
#   (HasFee), so code that has one of them asks it: lesson.fee, purchase.fee, group_class.fee;
# - only what is said about a booking still to be made (a price as a coach types it, the lowest rate) asks
#   Fees.now. test/services/fees/typed_figures_test.rb lists the files that may.
# Fees itself answers no sum: Fees.coach_receives_cents(8000) raises NoMethodError, so code written before
# fees could change fails in its tests instead of quietly using today's fee for an old booking.
#
# Every sum takes the amount due in cents (0 or more):
# - S$0 due: nothing is charged, so there is no fee (a lesson fully covered by credits or a 100% promo code).
# - under the lowest card payment (S$1.04 with the first fee): the charge is raised to it, so the fee on a
#   payment is never larger than the charge. At the lowest payment it is all of it.
# A package has its own lowest price (package_minimum_cents), so its fee is never more than its price.
module Fees
  # The fee HiCoach started with. It is the first row of the fees table in every database, and starts
  # before anything v1 or v2 ever booked.
  FIRST = { percent_hundredths: 360, flat_cents: 100, package_flat_cents: 50, package_hour_cents: 50 }.freeze
  FIRST_STARTS_AT = Time.utc(2000)

  # The sums for one fee's four numbers (Fee includes this).
  module Sums
    # What the payer is actually charged.
    def charge_cents(amount_due_cents)
      check!(amount_due_cents)
      return 0 if amount_due_cents.zero?

      [ amount_due_cents, minimum_charge_cents ].max
    end

    # The lowest card payment: the smallest one the fee on it doesn't pass (S$1.04 with the first fee).
    def minimum_charge_cents
      @minimum_charge_cents ||= begin
        charge = [ flat_cents, 1 ].max
        charge += 1 while percent_cents(charge) + flat_cents > charge
        charge
      end
    end

    # HiCoach's fee, taken from the coach's payout: the percentage rounded up to the cent (Decided 6 Dec
    # 2026, so HiCoach's revenue is never below what the rate predicts), plus the amount for each payment.
    def fee_cents(amount_due_cents)
      charge = charge_cents(amount_due_cents)
      return 0 if charge.zero?

      percent_cents(charge) + flat_cents
    end

    def coach_receives_cents(amount_due_cents)
      charge_cents(amount_due_cents) - fee_cents(amount_due_cents)
    end

    # HiCoach's fee on a package of this many hours bought for this price. Nothing paid, no fee.
    def package_fee_cents(price_cents, hours)
      check!(price_cents)
      check_hours!(hours)
      return 0 if price_cents.zero?

      percent_cents(price_cents) + package_flat_cents + package_hour_cents * hours
    end

    def package_coach_receives_cents(price_cents, hours)
      price_cents - package_fee_cents(price_cents, hours)
    end

    # HiCoach's fee on a month of a weekly class: a package's, for the minutes of the classes it pays
    # for. Part of an hour costs that part of the amount for an hour, rounded up to the cent.
    def monthly_fee_cents(price_cents, minutes)
      check!(price_cents)
      raise ArgumentError, "minutes must be a whole number, 1 or more (got #{minutes.inspect})" unless minutes.is_a?(Integer) && minutes >= 1
      return 0 if price_cents.zero?

      percent_cents(price_cents) + package_flat_cents + (package_hour_cents * minutes + 59) / 60
    end

    def monthly_coach_receives_cents(price_cents, minutes)
      price_cents - monthly_fee_cents(price_cents, minutes)
    end

    # The lowest price a package of this many hours can have: the smallest one its fee doesn't
    # exceed, so a coach never loses money on a sale. At that price the coach receives S$0.
    def package_minimum_cents(hours)
      check_hours!(hours)
      price = [ package_flat_cents + package_hour_cents * hours, 1 ].max
      price += 1 while package_fee_cents(price, hours) > price
      price
    end

    # The price to charge to receive at least this much from one payment, rounded up to the next
    # whole dollar (spec, "Showing the fee where a coach sets a price").
    def price_to_receive_cents(wanted_cents)
      check!(wanted_cents)
      whole_dollars_from(wanted_cents) { coach_receives_cents(_1) >= wanted_cents }
    end

    # The same for a whole package of this many hours.
    def package_price_to_receive_cents(wanted_cents, hours)
      check!(wanted_cents)
      whole_dollars_from(wanted_cents) { package_coach_receives_cents(_1, hours) >= wanted_cents }
    end

    # The rules in words, for the screens where a coach sets a price: "3.6% + S$1".
    def rule = Fees.words(percent_words, (Copy.money(flat_cents) if flat_cents.positive?))

    # "3.6% + S$0.50 + S$0.50 an hour"
    def package_rule
      Fees.words(percent_words, (Copy.money(package_flat_cents) if package_flat_cents.positive?),
                 ("#{Copy.money(package_hour_cents)} an hour" if package_hour_cents.positive?))
    end

    # "3.6%", "4%", "3.65%"; nil for no percentage.
    def percent_words = ("#{format('%g', percent_hundredths / 100.0)}%" if percent_hundredths.positive?)

    private

    def percent_cents(cents) = (cents * percent_hundredths + 9_999) / 10_000

    # The first whole-dollar price above the amount that the block accepts. The fee grows more slowly
    # than the price, so the search always ends.
    def whole_dollars_from(cents)
      price = (cents / 100 + 1) * 100
      price += 100 until yield(price)
      price
    end

    def check!(cents)
      raise ArgumentError, "amount must be a whole number of cents, 0 or more (got #{cents.inspect})" unless cents.is_a?(Integer) && cents >= 0
    end

    def check_hours!(hours)
      raise ArgumentError, "hours must be a whole number, 1 or more (got #{hours.inspect})" unless hours.is_a?(Integer) && hours >= 1
    end
  end

  # The fee in force now: what a lesson, class or package booked this moment takes.
  def self.now = at(Time.current)

  # The fee in force at a time: the latest one that had started by then and wasn't cancelled. The few rows
  # are read whole and picked from here, so asking twice in one request is one query (the time isn't in it).
  def self.at(time) = Fee.kept.order(:starts_at).select { _1.starts_at <= time }.last || first

  # The fee something was stamped with (HasFee). A stamped fee has started, so it can't be cancelled and its
  # numbers never change: each is read once and kept for the life of the process.
  def self.find(id) = (@found ||= {})[id] ||= Fee.find(id)

  # A change that is entered and hasn't started yet. There is never more than one (Fees::Change).
  def self.coming(now = Time.current) = Fee.kept.where("starts_at > ?", now).order(:starts_at).first

  # The first fee's row, written the first time a database is asked for a fee: a database loaded from
  # the schema has none. insert_all, because the v1 import asks too and saves nothing the normal way
  # (Import::V1::Quiet); two askers at once write one row (the index on starts_at).
  def self.first
    Fee.insert_all([ FIRST.merge(starts_at: FIRST_STARTS_AT) ])
    Fee.kept.find_by!(starts_at: FIRST_STARTS_AT)
  end

  def self.words(*parts) = parts.compact.join(" + ").presence || "no fee"
end
