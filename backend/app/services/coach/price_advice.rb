module Coach
  # What a coach sees under a price as they type it (spec, "Showing the fee where a coach sets a
  # price"): what they receive after HiCoach's fee, and the price to charge to receive the amount
  # they typed, rounded up to the next whole dollar. Sentences only; nothing is saved.
  #
  # Each answer is {receive_line, advice_line, suggested_cents, use_label}. The last three are nil
  # together when the suggested price would pass the most the price can be.
  module PriceAdvice
    RATE_CENTS = (Fees::MINIMUM_CHARGE_CENTS..CoachSport::MAX_RATE_CENTS)

    # An hourly rate, shown as one payment for a one-hour lesson: the S$1 is taken on each payment
    # whatever the lesson's length. per_student: the rate is each student's in a group class.
    def self.rate(rate_cents, per_student: false)
      raise ::Requests::Refused.new("invalid_rate", Copy.refusal("invalid_rate")) unless rate_cents.is_a?(Integer) && RATE_CENTS.cover?(rate_cents)

      start = per_student ? "From each student in a 1-hour class you receive" : "For a 1-hour lesson you receive"
      line = "#{start} #{Copy.money(Fees.coach_receives_cents(rate_cents))} after HiCoach's " \
             "#{Copy.money(Fees.fee_cents(rate_cents))} fee (#{Fees::RULE})."
      suggested = Fees.price_to_receive_cents(rate_cents)
      wanted = "#{Copy.money(rate_cents)}#{' from each student' if per_student}"
      { receive_line: line }.merge(advice(wanted, suggested, RATE_CENTS.max))
    end

    # A whole package's price. Coach::Packages#preview writes its own receive line.
    def self.package(price_cents, hours)
      suggested = Fees.package_price_to_receive_cents(price_cents, hours)
      advice(Copy.money(price_cents), suggested, Package.max_price_cents(hours))
    end

    def self.advice(wanted, suggested_cents, max_cents)
      return { advice_line: nil, suggested_cents: nil, use_label: nil } if suggested_cents > max_cents

      price = Copy.money(suggested_cents)
      { advice_line: "To receive #{wanted}, charge #{price}.", suggested_cents: suggested_cents, use_label: "Use #{price}" }
    end
    private_class_method :advice
  end
end
