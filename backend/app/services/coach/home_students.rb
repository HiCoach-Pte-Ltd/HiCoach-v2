module Coach
  # Home's "Your students" card (docs/requirements.md, "Coach Home, lesson cards and earnings data,
  # 8 Dec 2026"): the top students by what the coach earned from their lessons this month, and the
  # lines the coach can act on. nil when there is nothing to show, so Home draws no card.
  class HomeStudents
    # The top five (Joshua, 9 Dec 2026: "also have the next 2 top so top 5").
    TOP = 5
    QUIET_DAYS = 30
    # A package is about to finish with this much or less left to book (as on the lesson card).
    FINISHING_MINUTES = LessonCredit::OFFER_WITHIN_MINUTES
    # A lesson the student has asked for or holds, so the student counts as booking.
    BOOKING_STATUSES = %w[waiting_for_coach waiting_for_student confirmed completed].freeze

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @now = now.in_time_zone
    end

    def call
      top = top_students
      lines = [ finishing_line, quiet_line ].compact
      return nil if top.empty? && lines.empty?
      { heading: "Top by earnings in #{@now.strftime("%B")}", top: top, lines: lines }
    end

    private

    # This calendar month's earnings (Singapore, after HiCoach's fee) for each student, as
    # StudentEarnings counts them: the highest first, the same amount by name.
    def top_students
      month_start = @now.beginning_of_month
      totals = StudentEarnings.new(@coach).by_learner(earned_at: month_start...(month_start + 1.month))
      names = Learner.where(id: totals.keys).pluck(:id, :name).to_h
      totals.select { |_id, cents| cents.positive? }
            .sort_by { |id, cents| [ -cents, names[id], id ] }.first(TOP)
            .map { |id, cents| { name: names[id], earned_cents: cents } }
    end

    def finishing_line
      count = finishing_packages
      return nil if count.zero?
      count == 1 ? "1 package about to finish" : "#{count} packages about to finish"
    end

    # Packages a student bought and can still book with, with 2 hours or less not yet booked and
    # something still to be used: the next lessons finish them.
    def finishing_packages
      CreditBatch.where(coach_profile_id: @coach.id).where.not(package_purchase_id: nil).bookable(Credits.today(@now))
                 .includes(:credit_uses).to_a
                 .count { |batch| batch.left_minutes <= FINISHING_MINUTES && used_minutes(batch) < batch.minutes }
    end

    def used_minutes(batch) = batch.credit_uses.select { _1.status == "used" }.sum(&:minutes)

    def quiet_line
      count = quiet_students
      return nil if count.zero?
      count == 1 ? "1 student hasn't booked in #{QUIET_DAYS} days" : "#{count} students haven't booked in #{QUIET_DAYS} days"
    end

    # Students who have had a lesson with the coach, whose latest lesson (cancelled and declined ones
    # aside) started more than 30 days ago: nothing since, and nothing booked ahead.
    def quiet_students
      Lesson.where(coach_profile: @coach, status: BOOKING_STATUSES)
            .group(:learner_id)
            .having("MAX(starts_at) < ?", @now - QUIET_DAYS.days)
            .having("COUNT(*) FILTER (WHERE status IN ('confirmed', 'completed')) > 0")
            .count.size
    end
  end
end
