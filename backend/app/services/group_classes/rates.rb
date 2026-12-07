module GroupClasses
  # The coach's hourly rate per student by how many are in the class (spec, "Group classes", answers
  # of 8 Dec 2026): S$100 for one, S$60 each for two, S$50 each for three. A size with no rate takes
  # the nearest smaller size's rate, so the smallest class that can run needs a rate at or under it.
  # Kept on the class as {"1" => 10000, "2" => 6000}.
  class Rates
    RATE_CENTS = (Fees::MINIMUM_CHARGE_CENTS..CoachSport::MAX_RATE_CENTS)
    SIZES = (1..GroupClass::CAPACITIES.max)

    # From a request: [{students: 2, hourly_rate_cents: 6000}, ...]. Raises Requests::Refused
    # (class_rates) unless every row is a class size with a rate from S$1.04 to S$1,000, no size is
    # there twice, and a class of min_students has a rate.
    def self.read(given, min_students:)
      rows = given.is_a?(Array) ? given : []
      by_size = rows.filter_map { |row| [ whole(row[:students]), whole(row[:hourly_rate_cents]) ] if row.respond_to?(:key?) }.to_h
      fine = rows.any? && by_size.size == rows.size &&
             by_size.all? { |size, cents| size && SIZES.cover?(size) && cents && RATE_CENTS.cover?(cents) } &&
             by_size.keys.min <= min_students
      raise Requests::Refused.new("class_rates", Copy.refusal("class_rates")) unless fine

      new(by_size)
    end

    def self.whole(value)
      value.is_a?(Integer) ? value : Integer(value.to_s, 10, exception: false)
    end
    private_class_method :whole

    # by_size: {1 => 10000} or, as stored, {"1" => 10000}.
    def initialize(by_size)
      @by_size = by_size.transform_keys(&:to_i).sort.to_h
    end

    # As stored on the class.
    def to_h = @by_size.transform_keys(&:to_s)

    # As the coach typed them: [{students: 1, hourly_rate_cents: 10000}, ...].
    def typed = @by_size.map { |students, cents| { students: students, hourly_rate_cents: cents } }

    # The hourly rate each student pays in a class of this many.
    def for(students)
      size = @by_size.keys.reverse.find { _1 <= students } || @by_size.keys.first
      @by_size.fetch(size)
    end

    # What each student pays by class size, for the sizes the class can run at (from to up_to), one
    # row per size where the rate changes:
    #   { students_from: 4, students_to: 6, label: "4 to 6 students", hourly_rate_cents: 5500,
    #     hourly_rate: "S$55", price_cents: 8250, price: "S$82.50" }
    # price is one student's price for a class of this length.
    def bands(from:, up_to:, minutes:)
      firsts = [ from, *@by_size.keys.select { _1 > from && _1 <= up_to } ]
      firsts.each_with_index.map do |first, i|
        last = (firsts[i + 1] || up_to + 1) - 1
        cents = self.for(first)
        price_cents = Lesson.price_cents_for(cents, minutes)
        { students_from: first, students_to: last, label: label(first, last), hourly_rate_cents: cents,
          hourly_rate: Copy.money(cents), price_cents: price_cents, price: Copy.money(price_cents) }
      end
    end

    private

    def label(first, last)
      return "#{first} to #{last} students" if last > first

      first == 1 ? "1 student" : "#{first} students"
    end
  end
end
