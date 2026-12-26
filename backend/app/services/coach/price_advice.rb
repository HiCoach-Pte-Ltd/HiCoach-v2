module Coach
  # What a coach sees under a price as they type it (spec, "Showing the fee where a coach sets a
  # price"): what they receive after HiCoach's fee, and the price to charge to receive the amount
  # they typed, rounded up to the next whole dollar. Sentences only; nothing is saved.
  #
  # Each answer is {receive_line, advice_line, suggested_cents, use_label}. The last three are nil
  # together when the suggested price would pass the most the price can be.
  #
  # A price typed now is for bookings made now, so every figure is at the fee in force now (Fees.now), also
  # while a change is still to come: a lesson keeps the fee of the day it was booked. So the price of a lesson that is
  # booked already is at that lesson's own fee (lesson:), and with no advice, because it can only be lowered.
  module PriceAdvice
    NO_ADVICE = { advice_line: nil, suggested_cents: nil, use_label: nil }.freeze

    # An hourly rate, shown as one payment for a one-hour lesson: the amount for each payment is taken
    # whatever the lesson's length. per_student: the rate is each student's in a group class.
    def self.rate(rate_cents, per_student: false, lesson: nil)
      range = CoachSport.rate_range
      range = range.min..lesson.rate_cents if lesson
      raise ::Requests::Refused.new("invalid_rate", Copy.refusal("invalid_rate")) unless rate_cents.is_a?(Integer) && range.cover?(rate_cents)

      fee = lesson ? lesson.fee : Fees.now
      start = per_student ? "From each student in a 1-hour class you receive" : "For a 1-hour lesson you receive"
      line = "#{start} #{Copy.money(fee.coach_receives_cents(rate_cents))} after HiCoach's " \
             "#{Copy.money(fee.fee_cents(rate_cents))} fee (#{fee.rule})."
      return { receive_line: line }.merge(NO_ADVICE) if lesson

      suggested = fee.price_to_receive_cents(rate_cents)
      wanted = "#{Copy.money(rate_cents)}#{' from each student' if per_student}"
      { receive_line: line }.merge(advice(wanted, suggested, range.max))
    end

    # A whole package's price. Coach::Packages#preview writes its own receive line.
    def self.package(price_cents, hours)
      suggested = Fees.now.package_price_to_receive_cents(price_cents, hours)
      advice(Copy.money(price_cents), suggested, Package.max_price_cents(hours))
    end

    def self.advice(wanted, suggested_cents, max_cents)
      return NO_ADVICE if suggested_cents > max_cents

      price = Copy.money(suggested_cents)
      { advice_line: "To receive #{wanted}, charge #{price}.", suggested_cents: suggested_cents, use_label: "Use #{price}" }
    end
    private_class_method :advice
  end
end
