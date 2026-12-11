module GroupClasses
  # The coach's hourly rate per student by how many are in the class (spec, "Group classes", answers
  # of 8 Dec 2026): S$100 for one, S$60 each for two, S$50 each for three. The largest size with a
  # rate is the most a class takes, and a class needs a rate for every size it can run at.
  # Kept on the class as {"1" => 10000, "2" => 6000}.
  class Rates
    RATE_CENTS = (Fees::MINIMUM_CHARGE_CENTS..CoachSport::MAX_RATE_CENTS)
    SIZES = (1..GroupClass::CAPACITIES.max)

    # From a request: [{students: 2, hourly_rate_cents: 6000}, ...]. Raises Requests::Refused
    # (class_rates, or code) unless every row is a class size from 1 to 30 with a rate from S$1.04 to S$1,000
    # and no size is there twice.
    def self.read(given, code: "class_rates")
      rows = given.is_a?(Array) ? given : []
      by_size = rows.filter_map { |row| [ whole(row[:students]), whole(row[:hourly_rate_cents]) ] if row.respond_to?(:key?) }.to_h
      fine = rows.any? && by_size.size == rows.size &&
             by_size.all? { |size, cents| size && SIZES.cover?(size) && cents && RATE_CENTS.cover?(cents) }
      refuse(code) unless fine

      new(by_size)
    end

    def self.refuse(code = "class_rates")
      raise Requests::Refused.new(code, Copy.refusal(code))
    end

    def self.whole(value)
      value.is_a?(Integer) ? value : Integer(value.to_s, 10, exception: false)
    end
    private_class_method :whole

    # by_size: {1 => 10000} or, as stored, {"1" => 10000}.
    def initialize(by_size)
      @by_size = by_size.transform_keys(&:to_i).sort.to_h
    end

    # The rates for classes of up to this many.
    def up_to(students) = Rates.new(@by_size.select { |size, _| size <= students })

    def sizes = @by_size.keys

    # As stored on the class.
    def to_h = @by_size.transform_keys(&:to_s)

    # As the coach typed them: [{students: 1, hourly_rate_cents: 10000}, ...].
    def typed = @by_size.map { |students, cents| { students: students, hourly_rate_cents: cents } }

    # The largest class size with a rate: the most a class can take.
    def largest = @by_size.keys.last

    # Raises Requests::Refused (class_rates) unless every size the class can run at has a rate.
    def refuse_unless_set!(from:, up_to:)
      self.class.refuse unless (from..up_to).all? { @by_size.key?(_1) }
    end

    # The hourly rate each student pays in a class of this many.
    def for(students) = @by_size.fetch(students)

    # What each student pays by class size, for the sizes the class can run at:
    #   { students: 4, label: "4 students", hourly_rate_cents: 5500, hourly_rate: "S$55",
    #     price_cents: 8250, price: "S$82.50" }
    # price is one student's price for a class of this length, with their share of its distance charge.
    def rows(from:, up_to:, minutes:, surcharge_cents: 0)
      (from..up_to).map do |students|
        cents = self.for(students)
        price_cents = Lesson.price_cents_for(cents, minutes) + Price.share(surcharge_cents, students)
        { students: students, label: students == 1 ? "1 student" : "#{students} students", hourly_rate_cents: cents,
          hourly_rate: Copy.money(cents), price_cents: price_cents, price: Copy.money(price_cents) }
      end
    end
  end
end
