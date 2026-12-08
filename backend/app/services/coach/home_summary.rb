module Coach
  # Everything the coach's Home screen shows, worked out here so the app only displays it.
  class HomeSummary
    TODAY_STATUSES = %w[confirmed completed waiting_for_student].freeze
    NEXT_STATUSES = %w[confirmed waiting_for_student].freeze
    SATURDAY = 6 # Date#cwday, Monday = 1

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @now = now.in_time_zone
    end

    def call
      {
        coach: { first_name: @coach.user.name.split.first, photo_url: @coach.photo_link },
        today: { date: today.iso8601, lessons: LessonCard.for_list(todays_lessons.to_a, now: @now), next_lesson: next_lesson },
        money: money,
        month: month,
        students: HomeStudents.new(@coach, now: @now).call,
        requests_waiting: requests_waiting,
        calendar_connected: @coach.user.calendar_connections.exists?,
        setup: SetupProgress.new(@coach).call
      }
    end

    private

    def today
      @now.to_date
    end

    def money
      withdraw_on = today + ((SATURDAY - today.cwday) % 7)
      {
        wallet_cents: @coach.coach_earnings.sum(:amount_cents) - @coach.withdrawals.sum(:amount_cents),
        withdraw_by: Time.zone.local(withdraw_on.year, withdraw_on.month, withdraw_on.day, 23, 59).iso8601,
        paid_on: (withdraw_on + 1).iso8601
      }
    end

    # All amounts are after HiCoach's fee, which is what the coach receives.
    def month
      {
        name: @now.strftime("%B"),
        earned_cents: earned_cents,
        booked_cents: booked_cents,
        best_month_cents: best_month_cents
      }
    end

    # Earnings of every source that reached the wallet this calendar month (Singapore), by when
    # they were earned. null for a coach who has never earned, so the app shows no figure, not S$0.
    def earned_cents
      return nil unless @coach.coach_earnings.exists?
      @coach.coach_earnings.where(earned_at: month_start...(month_start + 1.month)).sum(:amount_cents)
    end

    # Confirmed lessons later this month, not charged yet (a lesson is charged at its end time),
    # each at what the coach would receive. No credits exist yet, so each counts as a card payment.
    def booked_cents
      Lesson.where(coach_profile: @coach, status: "confirmed", starts_at: month_start...(month_start + 1.month))
            .where("ends_at > ?", @now)
            .group(:rate_cents, Arel.sql("ROUND(EXTRACT(EPOCH FROM (ends_at - starts_at)) / 60)::int")).count
            .sum { |(rate_cents, minutes), count| Fees.coach_receives_cents(Lesson.price_cents_for(rate_cents, minutes)) * count }
    end

    # The highest total of any earlier calendar month (Singapore); null when none has earnings.
    def best_month_cents
      @coach.coach_earnings.where(earned_at: ...month_start)
            .group(Arel.sql("date_trunc('month', earned_at AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore')"))
            .sum(:amount_cents).values.max
    end

    def month_start
      @now.beginning_of_month
    end

    def todays_lessons
      Lesson.where(coach_profile: @coach, status: TODAY_STATUSES)
            .between(@now.beginning_of_day, @now.beginning_of_day + 1.day)
            .includes(:learner, :payer, :recurring_series, :cancellation, :reschedule_requests)
            .order(:starts_at)
    end

    # The first lesson that will happen on a later Singapore day, so the app can show what is next
    # when today is free. Lessons waiting for the coach are not planned yet, so they are not "next".
    def next_lesson
      lesson = Lesson.where(coach_profile: @coach, status: NEXT_STATUSES)
                     .where(starts_at: (@now.beginning_of_day + 1.day)..)
                     .includes(:learner, :payer, :recurring_series, :cancellation, :reschedule_requests)
                     .order(:starts_at).first
      LessonCard.for_list([ lesson ], now: @now).first if lesson
    end

    def requests_waiting
      Requests.waiting_count(@coach)
    end
  end
end
