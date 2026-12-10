module GroupClasses
  # What a place in a class costs one student, in cents (spec, "Paying per class, the hold").
  module Price
    # With this many students. Fewer than the class needs pay the price for the fewest it runs
    # with, so nobody pays more than was held.
    def self.cents(group_class, students)
      size = students.clamp(group_class.min_students, group_class.capacity)
      Fees.charge_cents(Lesson.price_cents_for(group_class.rate_card.for(size), group_class.duration_minutes))
    end

    # The most a place can cost, over every size the class can run at: what is held on the card.
    def self.most_cents(group_class)
      (group_class.min_students..group_class.capacity).map { cents(group_class, _1) }.max
    end

    # The price once the class has started: nobody can join or leave after that.
    def self.final_cents(group_class) = cents(group_class, group_class.joined)
  end
end
