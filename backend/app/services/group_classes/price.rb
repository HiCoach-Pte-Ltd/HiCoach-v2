module GroupClasses
  # What a place in a class costs one student, in cents (spec, "Paying per class, the hold").
  module Price
    # With this many students, for the whole class. Fewer than the class needs pay the price for the
    # fewest it runs with, so nobody pays more than was held.
    def self.cents(group_class, students)
      Fees.charge_cents(Lesson.price_cents_for(group_class.rate_card.for(size(group_class, students)), group_class.duration_minutes))
    end

    # The class size whose rate this many students pay.
    def self.size(group_class, students) = students.clamp(group_class.min_students, group_class.capacity)

    # The most a place can cost, over every size the class can run at: what is held on the card.
    def self.most_cents(group_class)
      (group_class.min_students..group_class.capacity).map { cents(group_class, _1) }.max
    end

    # What each student in the class pays: nobody can join or leave once it has started. Someone who
    # cancelled late counts unless the coach chose otherwise (LateCancel).
    def self.final_cents(group_class) = due_cents(group_class, cents(group_class, group_class.counted))

    # What one place costs: a place cancelled late keeps the price it had then (LateCancel).
    def self.place_cents(place)
      place.late? ? due_cents(place.group_class, place.late_charge_cents) : final_cents(place.group_class)
    end

    # The part of a whole class's price that is due when weather stopped it (WeatherStop): the
    # minutes played out of the class's length, half a cent rounded up. All of it otherwise.
    def self.due_cents(group_class, cents, played = group_class.weather_played_minutes)
      length = group_class.duration_minutes
      return cents if played.nil? || played == length

      Fees.charge_cents((cents * played * 2 + length) / (length * 2))
    end
  end
end
