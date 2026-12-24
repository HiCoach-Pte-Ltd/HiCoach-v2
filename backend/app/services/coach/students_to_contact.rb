module Coach
  # The students a coach may want to get in touch with now (docs/requirements.md, "Earnings
  # dashboard"), each with what to say it about:
  #   credit    their credit runs out in the next 30 days
  #   package   a package about to finish: 2 hours or less not yet booked, and no next one bought or on its way
  #   quiet     no lesson or group class in the last 30 days and none booked
  # Home counts the last two with the same rules (HomeStudents). Someone whose account is closed or
  # switched off is in none of them: nothing can be sent to them.
  class StudentsToContact
    QUIET_DAYS = 30
    EXPIRING_DAYS = 30
    # A package is about to finish with this much or less left to book (as on the lesson card).
    FINISHING_MINUTES = LessonCredit::OFFER_WITHIN_MINUTES
    # A lesson the student has asked for or holds, so the student counts as booking.
    BOOKING_STATUSES = %w[waiting_for_coach waiting_for_student confirmed completed].freeze
    HAD_STATUSES = %w[confirmed completed].freeze

    def initialize(coach_profile, now:)
      @coach = coach_profile
      @now = now.in_time_zone
      @today = Credits.today(@now)
    end

    # [{name, line, action, learner_id, payer_id}], each student once, what is most urgent first.
    # action: "message" (a chat with payer_id) or "send_package" (to learner_id, payer_id).
    def call
      people = Chat::People.new(@coach)
      (credit_rows + package_rows + quiet_rows).select { people.ids.include?(_1[:payer_id]) }
                                               .uniq { _1[:learner_id] || _1[:payer_id] }
    end

    # Packages a student bought and can still book with, with 2 hours or less not yet booked and
    # something still to be used: the next lessons finish them. Not one whose unused credit was taken
    # back (the student's bank took its payment back: Packages::Chargeback): lessons didn't finish it.
    # As on the lesson card (LessonCredit), not one whose buyer has the next package already, or whose package buys it by itself.
    def finishing_packages
      @finishing_packages ||= batches.select(&:from_package?).group_by { [ _1.payer_id, _1.sport_id ] }.values.flat_map do |packages|
        finishing = packages.select do |batch|
          batch.paid_back_minutes.zero? && batch.left_minutes <= FINISHING_MINUTES && used_minutes(batch) < batch.minutes &&
            (packages - [ batch ]).none? { _1.left_minutes.positive? }
        end
        # Asked last: it asks the database about the buyer.
        finishing.any? && ::Packages::Renew.next_cents(packages, now: @now) ? [] : finishing
      end
    end

    # The ids of students who have had a lesson or a group class with the coach, whose latest (cancelled and
    # declined ones aside) started more than 30 days ago: nothing since, and nothing booked ahead.
    def quiet_learner_ids
      @quiet_learner_ids ||= begin
        since = @now - QUIET_DAYS.days
        booked = lessons.where(status: BOOKING_STATUSES).where(starts_at: since..).pluck(:learner_id) +
                 reachable(StudentClasses.ahead(@coach, nil, since)).pluck(:learner_id)
        had.flat_map { _1.distinct.pluck(:learner_id) }.uniq - booked
      end
    end

    private

    def lessons = reachable(Lesson.where(coach_profile: @coach))
    def reachable(scope) = scope.where.not(payer_id: Identity::Access.shut.select(:id))

    # Every lesson and group class they had.
    def had
      [ lessons.where(status: HAD_STATUSES), reachable(StudentClasses.taught(@coach, nil, @now)) ]
    end

    # Credit that can still be booked with, the soonest to run out first. One that is all used up is in no list.
    def batches
      @batches ||= reachable(CreditBatch.where(coach_profile_id: @coach.id)).bookable(@today).not_used_up
                   .includes(:credit_uses, :payer, :lesson, package_purchase: [ :package, :package_link, :payer, :card_disputes ]).to_a
    end

    def used_minutes(batch) = batch.credit_uses.select { _1.status == "used" }.sum(&:minutes)

    def credit_rows
      expiring = batches.select { _1.expires_on <= @today + EXPIRING_DAYS && _1.left_minutes.positive? }
      expiring.group_by { [ learner_id_of(_1), _1.payer_id ] }.map do |(learner_id, payer_id), list|
        row(learner_id, payer_id, "#{Copy.credits(list.sum(&:left_minutes))}, ends #{list.first.expires_on.strftime('%-d %b')}", "message")
      end
    end

    def package_rows
      finishing_packages.map do |batch|
        learner_id = learner_id_of(batch)
        left = batch.left_minutes
        row(learner_id, batch.payer_id, left.zero? ? "Every hour of the package is booked" : "#{Copy.duration(left)} left in the package",
            learner_id ? "send_package" : "message")
      end
    end

    # The latest to have stopped first.
    def quiet_rows
      latest = had.flat_map { _1.where(learner_id: quiet_learner_ids).pluck(:learner_id, :payer_id, :starts_at) }
                  .sort_by(&:last).reverse.uniq(&:first)
      latest.map { |learner_id, payer_id, starts_at| row(learner_id, payer_id, "Last lesson #{short(starts_at.in_time_zone.to_date)}", "message") }
    end

    def row(learner_id, payer_id, line, action)
      { name: names[learner_id] || User.find(payer_id).name, line: line, action: action, learner_id: learner_id, payer_id: payer_id }
    end

    # The student a package counts for, or the student of the lesson credit was given back for.
    def learner_id_of(batch)
      @package_learners ||= StudentEarnings.new(@coach).learners_of(batches.filter_map(&:package_purchase))
      @package_learners[batch.package_purchase_id] || batch.lesson&.learner_id
    end

    def names
      @names ||= Learner.where(id: quiet_learner_ids + batches.filter_map { learner_id_of(_1) }).pluck(:id, :name).to_h
    end

    # "4 Jan", with the year when it isn't this one's.
    def short(date) = date.year == @today.year ? date.strftime("%-d %b") : Copy.day_year(date)
  end
end
