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

    # A month of a weekly class, from each student who pays monthly: what is received depends on how
    # many classes the month has, so both are said. The suggested price is for the month with five.
    def self.month(price_cents, duration_minutes)
      refuse("link_length") unless duration_minutes && LessonLinks::Form::LENGTHS.include?(duration_minutes)
      range = GroupClasses::Monthly.min_price_cents(duration_minutes)..GroupClasses::Monthly.max_price_cents(duration_minutes)
      raise ::Requests::Refused.new("class_monthly_price", Copy.class_monthly_price(range)) unless price_cents && range.cover?(price_cents)

      five = 5 * duration_minutes
      line = "From each student you receive #{Copy.money(Fees.monthly_coach_receives_cents(price_cents, five))} in a month with 5 classes and " \
             "#{Copy.money(Fees.monthly_coach_receives_cents(price_cents, 4 * duration_minutes))} in one with 4, after HiCoach's fee (#{Fees::PACKAGE_RULE})."
      { receive_line: line }.merge(advice("#{Copy.money(price_cents)} from each student", Fees.monthly_price_to_receive_cents(price_cents, five), range.max))
    end

    def self.refuse(code) = raise(::Requests::Refused.new(code, Copy.refusal(code)))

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
    private_class_method :advice, :refuse
  end
end
