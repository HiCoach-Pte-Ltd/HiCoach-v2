module Coach
  # Everything the coach's Home screen shows, worked out here so the app only displays it.
  class HomeSummary
    TODAY_STATUSES = %w[confirmed completed waiting_for_student].freeze
    SATURDAY = 6 # Date#cwday, Monday = 1

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @now = now.in_time_zone
    end

    def call
      {
        coach: { first_name: @coach.user.name.split.first, photo_url: @coach.photo_url },
        today: { date: today.iso8601, lessons: todays_lessons.map { LessonCard.call(_1) } },
        money: money,
        month: month,
        requests_waiting: requests_waiting,
        calendar_connected: @coach.user.calendar_connections.exists?
      }
    end

    private

    def today
      @now.to_date
    end

    def money
      withdraw_on = today + ((SATURDAY - today.cwday) % 7)
      {
        # null for a coach who has never earned, so the app shows no figure rather than S$0
        this_week_cents: earning_lessons.empty? ? nil : earned_cents(@now.beginning_of_week...(@now.beginning_of_week + 1.week)),
        wallet_cents: @coach.coach_earnings.sum(:amount_cents) - @coach.withdrawals.sum(:amount_cents),
        withdraw_by: Time.zone.local(withdraw_on.year, withdraw_on.month, withdraw_on.day, 23, 59).iso8601,
        paid_on: (withdraw_on + 1).iso8601
      }
    end

    def month
      this_month_start = @now.beginning_of_month
      earlier = earning_lessons.select { _1.starts_at < this_month_start }
                               .group_by { _1.starts_at.in_time_zone.beginning_of_month }
                               .transform_values { |lessons| lessons.sum(&:rate_cents) }
      {
        name: @now.strftime("%B"),
        so_far_cents: earned_cents(this_month_start..@now),
        best_month_cents: earlier.values.max
      }
    end

    # The one rule for what the coach earns from (gross, the full lesson price): lessons that are
    # confirmed or completed, and lessons a student cancelled (the coach keeps the money, waived or
    # not). "This week" and the month figures both add these up.
    def earning_lessons
      @earning_lessons ||= Lesson.where(coach_profile: @coach, status: %w[confirmed completed cancelled])
                                 .includes(:cancellation).select { earns?(_1) }
    end

    def earns?(lesson)
      lesson.status != "cancelled" || lesson.cancellation&.charged?
    end

    def earned_cents(range)
      earning_lessons.select { range.cover?(_1.starts_at) }.sum(&:rate_cents)
    end

    def todays_lessons
      Lesson.where(coach_profile: @coach, status: TODAY_STATUSES)
            .between(@now.beginning_of_day, @now.beginning_of_day + 1.day)
            .includes(:learner, :payer, :recurring_series, :cancellation, :reschedule_requests)
            .order(:starts_at)
    end

    def requests_waiting
      Lesson.where(coach_profile: @coach).waiting_for_coach.count +
        RecurringSeries.where(coach_profile: @coach, status: "waiting_for_coach").count +
        RescheduleRequest.joins(:lesson).where(status: "waiting", lessons: { coach_profile_id: @coach.id }).count
    end
  end
end
