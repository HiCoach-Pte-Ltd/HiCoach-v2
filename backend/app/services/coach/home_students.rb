module Coach
  # Home's "Your students" card (docs/requirements.md, "Coach Home, lesson cards and earnings data,
  # 8 Dec 2026"): the top students by what the coach earned from their lessons this month, and the
  # lines the coach can act on. nil when there is nothing to show, so Home draws no card.
  class HomeStudents
    TOP = 3
    QUIET_DAYS = 30
    # A lesson the student has asked for or holds, so the student counts as booking.
    BOOKING_STATUSES = %w[waiting_for_coach waiting_for_student confirmed completed].freeze

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @now = now.in_time_zone
    end

    def call
      top = top_students
      lines = [ quiet_line ].compact
      return nil if top.empty? && lines.empty?
      { heading: "Top by earnings in #{@now.strftime("%B")}", top: top, lines: lines }
    end

    private

    # This calendar month's earnings (Singapore, after HiCoach's fee) that came from a lesson, added
    # up for each student: the highest first, the same amount by name. Package money paid upfront
    # has no lesson, so it joins when packages are built.
    def top_students
      month_start = @now.beginning_of_month
      @coach.coach_earnings.joins(lesson: :learner)
            .where(earned_at: month_start...(month_start + 1.month))
            .group("learners.id", "learners.name")
            .having("SUM(coach_earnings.amount_cents) > 0")
            .order(Arel.sql("SUM(coach_earnings.amount_cents) DESC, learners.name, learners.id"))
            .limit(TOP)
            .sum(:amount_cents)
            .map { |(_id, name), cents| { name: name, earned_cents: cents } }
    end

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
