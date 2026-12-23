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
    # at its end time): the card's part after the fee, its distance charge included, what HiCoach pays for
    # a code of its own, and the credit it holds at what that credit will put in the wallet (a "Paid per
    # lesson" package's share; nothing for credit that was paid upfront or given back).
    def lessons(range)
      lessons = Lesson.where(coach_profile: @coach, status: "confirmed", starts_at: range)
                      .where("ends_at > ?", @now).includes(:payer, :promo_code).to_a
      credit = LessonCredit.for(lessons, now: @now)
      lessons.map do |lesson|
        payment = Lessons::Payment.new(lesson, now: @now)
        card = payment.card_cents.positive? ? lesson.fee.coach_receives_cents(payment.card_cents) : 0
        [ lesson, card + payment.hicoach_pays_cents + credit.dig(lesson.id, :wallet_cents).to_i ]
      end
    end

    def class_cents(range) = classes(range).sum { |_, cents| cents }

    # [[group class, cents]] for the classes in the range that would run as they stand: each student in
    # one pays the rate for the number who have joined, so a class counts that many payments, each
    # after the fee, and one for each student who cancelled late. A student who pays monthly counts the
    # class's share of their month (GroupClasses::Monthly). A class with fewer students than it
    # needs is left out until its last check for that is behind it, or it has started: it can't be
    # cancelled for it any more.
    def classes(range)
      classes = @coach.group_classes.with_students.where(starts_at: range).where("ends_at > ?", @now)
                      .includes(:group_class_series, :places, :accepted_no_shows, month_shares: :class_month)
      classes.filter_map do |group_class|
        counted = group_class.places.count(&:counts?)
        next if counted < group_class.min_students && !group_class.runs_with_any? && group_class.starts_at > @now

        [ group_class, self.class.class_worth(group_class) ]
      end
    end

    # What a class with these students in it pays the coach, less what weather stopped of it. Nothing for one the
    # coach didn't show up for.
    def self.class_worth(group_class)
      return 0 if group_class.missed_by_coach?

      price = GroupClasses::Price.cents(group_class, group_class.places.count(&:counts?))
      paid = group_class.places.reject(&:monthly).filter_map { _1.late? ? _1.late_charge_cents : (price if _1.status == "confirmed") }
      paid.sum { group_class.fee.coach_receives_cents(GroupClasses::Price.due_cents(group_class, _1)) } + GroupClasses::Monthly.coach_cents(group_class)
    end
  end
end
