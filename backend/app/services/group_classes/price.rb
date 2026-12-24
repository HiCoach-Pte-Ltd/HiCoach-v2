module GroupClasses
  # What a place in a class costs one student, in cents (spec, "Paying per class, the hold"). For a
  # GroupClass, or a request that asks for one (AsksForClass).
  #
  # A class a student started can have the coach's distance charge for its place (surcharge_cents). It is
  # split among the students (Joshua, 11 Dec 2026), so it is part of the price for each class size.
  #
  # The lowest card payment is that of the class's own fee, or the request's (HasFee): every place in a
  # class costs the same, whenever it was taken.
  module Price
    # With this many students, for the whole class. Fewer than the class needs pay the price for the
    # fewest it runs with, so nobody pays more than was held. trip: false leaves the distance out, for a
    # class that isn't happening.
    def self.cents(group_class, students, trip: true)
      students = size(group_class, students)
      class_cents = Lesson.price_cents_for(group_class.rate_card.for(students), group_class.duration_minutes)
      group_class.fee.charge_cents(class_cents + (trip ? share(group_class.surcharge_cents, students) : 0))
    end

    # One student's part of the distance charge, rounded up to the cent.
    def self.share(surcharge_cents, students) = surcharge_cents.ceildiv(students)

    # What each student pays by class size, for the sizes the class can run at (Rates#rows).
    def self.rows(group_class)
      group_class.rate_card.rows(from: group_class.min_students, up_to: group_class.capacity,
                                 minutes: group_class.duration_minutes, surcharge_cents: group_class.surcharge_cents)
    end

    # Those rows in one sentence: "Each student pays S$90 with 2 in the class, S$75 with 3 or S$82.50
    # with 4.", or with many sizes "Each student pays S$40 to S$90, by how many are in the class."
    def self.line(rows)
      low, high = rows.map { _1[:price_cents] }.minmax
      return "Each student pays #{Copy.money(low)}." if low == high
      return "Each student pays #{Copy.money(low)} to #{Copy.money(high)}, by how many are in the class." if rows.size > 4

      # Sizes next to each other with one price are said once: "S$60 with 1 in the class, S$50 with 2, or S$45 with 3 or 4."
      groups = rows.slice_when { |a, b| a[:price_cents] != b[:price_cents] }.to_a
      sizes = groups.each_with_index.map do |group, i|
        first, last = group.first[:students], group.last[:students]
        count = first == last ? first : "#{first} #{last - first > 1 ? 'to' : 'or'} #{last}"
        "#{group.first[:price]} with #{count}#{' in the class' if i.zero?}"
      end
      last_or = groups.size < rows.size ? ", or " : " or "
      "Each student pays #{sizes.to_sentence(two_words_connector: last_or, last_word_connector: last_or)}."
    end

    # When a place costs less than the lowest card payment at some class size: "HiCoach doesn't allow a payment
    # below S$1.04, so a price under that is charged as S$1.04." nil otherwise.
    def self.least_line(group_class)
      least = group_class.fee.minimum_charge_cents
      return unless rows(group_class).any? { _1[:price_cents].positive? && _1[:price_cents] < least }

      "#{Copy.least_payment(group_class.fee)}, so a price under that is charged as #{Copy.money(least)}."
    end

    # The class size whose rate this many students pay.
    def self.size(group_class, students) = students.clamp(group_class.min_students, group_class.capacity)

    # The most a place can cost, over every size the class can run at: what is held on the card.
    #
    # with_starter: for a friend in a class a student started, while that student is in it. The class goes with that
    # student (GiveUp, PlaceLost), so a friend is never alone in it: the price for two is the first that counts.
    def self.most_cents(group_class, with_starter: false)
      fewest = with_starter ? [ group_class.min_students, 2 ].max : group_class.min_students
      (fewest..group_class.capacity).map { cents(group_class, _1) }.max
    end

    # The most this learner's place can cost: what is held for it.
    def self.most_for(group_class, learner_id)
      starter = group_class.started_by_id
      most_cents(group_class, with_starter: !starter.nil? && learner_id != starter && group_class.places.confirmed.exists?(learner_id: starter))
    end

    # What each student in the class pays: nobody can join or leave once it has started. Someone who
    # cancelled late counts unless the coach chose otherwise (LateCancel).
    # played: the minutes played, when that isn't on the class yet (Disagreements::ClassChargeAfterAll).
    def self.final_cents(group_class, played = group_class.weather_played_minutes)
      due_cents(group_class, cents(group_class, group_class.counted), played)
    end

    # What one place costs: nothing once a student's report that the coach didn't show up is accepted (NoShows). A place cancelled late keeps the price it had then (LateCancel).
    def self.place_cents(place)
      return 0 if place.missed_by_coach?
      # The money a paid month's place got back is what it costs, once HiCoach decided for the coach.
      return place.disagreement.charge_cents if place.charged_after_all? && place.disagreement&.charge_cents

      place.late? ? due_cents(place.group_class, place.late_charge_cents) : final_cents(place.group_class)
    end

    # The part of a whole class's price that is due when weather stopped it (WeatherStop): the
    # minutes played out of the class's length, half a cent rounded up. All of it otherwise.
    def self.due_cents(group_class, cents, played = group_class.weather_played_minutes)
      length = group_class.duration_minutes
      return cents if played.nil? || played == length

      group_class.fee.charge_cents((cents * played * 2 + length) / (length * 2))
    end
  end
end
