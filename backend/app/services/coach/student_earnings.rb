module Coach
  # What the coach earned from each student, after HiCoach's fee: { learner id => cents }. Shared by
  # Home's "Your students" (this month) and the Students tab (all time), so the two always agree.
  # Money from a lesson or a place in a group class counts for its student, a chargeback taking its amount off; package
  # money with no lesson (paid upfront, or for credit that expired unused) counts for the student the
  # package was sent to, or else the first student its buyer booked for with the coach. Until they
  # book, it is in nobody's total. Credit for money taken early counts for the student of its lesson.
  class StudentEarnings
    def initialize(coach_profile)
      @coach = coach_profile
    end

    # range: the times it counts in (CoachEarning::COUNTS_AT), or nil for all time.
    def by_learner(range: nil)
      totals = scope(range).where.not(lesson_id: nil).group("lessons.learner_id").sum(:amount_cents)
      from_classes = scope(range).where.not(group_class_place_id: nil).group("group_class_places.learner_id").sum(:amount_cents)
      totals.merge!(from_classes) { |_learner_id, lessons, classes| lessons + classes }
      package_totals(range).each { |learner_id, cents| totals[learner_id] = totals.fetch(learner_id, 0) + cents }
      totals
    end

    # { purchase id => learner id } for packages: the student it was sent to, or else the first
    # student its buyer booked for; a package with neither is left out.
    def learners_of(purchases)
      # Listed latest first, so the earliest student of each payer is the one kept.
      first_student = CoachStudent.where(coach_profile_id: @coach.id, payer_id: purchases.map(&:payer_id))
                                  .order(joined_on: :desc, created_at: :desc, id: :desc).pluck(:payer_id, :learner_id).to_h
      purchases.to_h { [ _1.id, _1.package_link&.learner_id || _1.card_payment&.lesson&.learner_id || first_student[_1.payer_id] ] }.compact
    end

    private

    def scope(range)
      range ? @coach.coach_earnings.counted_in(range) : @coach.coach_earnings.with_occasion
    end

    def package_totals(range)
      by_purchase = scope(range).where(lesson_id: nil).where.not(package_purchase_id: nil)
                                    .group(:package_purchase_id).sum(:amount_cents)
      return {} if by_purchase.empty?

      learners_of(PackagePurchase.where(id: by_purchase.keys).includes(:package_link).to_a)
        .each_with_object(Hash.new(0)) { |(purchase_id, learner_id), totals| totals[learner_id] += by_purchase[purchase_id] }
    end
  end
end
