module Coach
  # What the coach would receive, after HiCoach's fee, for what is booked and isn't over yet. Used by
  # Home's "more booked" figure and the "Earnings" screen.
  class ExpectedEarnings
    def initialize(coach_profile, now:)
      @coach = coach_profile
      @now = now
    end

    # Everything in the range of times, in cents.
    def cents(range) = lessons(range).sum { |_, cents| cents } + class_cents(range)

    # [[lesson, cents]] for the confirmed lessons in the range, not charged yet (a lesson is charged
    # at its end time): the card's part after the fee, its distance charge included, and the credit it
    # holds at what that credit will put in the wallet (a "Paid per lesson" package's share; nothing
    # for credit that was paid upfront or given back).
    def lessons(range)
      lessons = Lesson.where(coach_profile: @coach, status: "confirmed", starts_at: range)
                      .where("ends_at > ?", @now).includes(:payer).to_a
      credit = LessonCredit.for(lessons, now: @now)
      lessons.map do |lesson|
        card_cents = Lessons::Payment.new(lesson, now: @now).card_cents
        [ lesson, (card_cents.positive? ? Fees.coach_receives_cents(card_cents) : 0) + credit.dig(lesson.id, :wallet_cents).to_i ]
      end
    end

    def class_cents(range) = classes(range).sum { |_, cents| cents }

    # [[group class, cents]] for the classes in the range that would run as they stand: each student in
    # one pays the rate for the number who have joined, so a class counts that many payments, each
    # after the fee. A class with fewer students than it needs is left out: it is cancelled the night
    # before unless more join.
    def classes(range)
      classes = @coach.group_classes.with_students.where(starts_at: range).where("ends_at > ?", @now).to_a
      joined = GroupClasses::Card.joined_counts(classes)
      classes.filter_map do |group_class|
        students = joined[group_class.id]
        next if students < group_class.min_students

        price = Lesson.price_cents_for(group_class.rate_card.for(students), group_class.duration_minutes)
        [ group_class, Fees.coach_receives_cents(price) * students ]
      end
    end
  end
end
