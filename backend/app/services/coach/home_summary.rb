module Coach
  # Everything the coach's Home screen shows, worked out here so the app only displays it.
  class HomeSummary
    TODAY_STATUSES = %w[confirmed completed waiting_for_student].freeze
    NEXT_STATUSES = %w[confirmed waiting_for_student].freeze

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @now = now.in_time_zone
    end

    def call
      {
        coach: { first_name: Copy.first_name(@coach.user.name), photo_url: @coach.photo_link },
        today: { date: today.iso8601, lessons: LessonCard.for_list(todays_lessons.to_a, now: @now),
                 group_classes: GroupClasses::Card.between(@coach, today_from, day_start + 1.day, now: @now),
                 next_lesson: next_lesson_card, next_class: next_class_card },
        money: money,
        month: month,
        students: HomeStudents.new(@coach, now: @now).call,
        requests_waiting: requests_waiting,
        unread_messages: Chat::Unread.total_for_coach(@coach),
        calendar_connected: @coach.user.calendar_connections.exists?,
        setup: SetupProgress.new(@coach).call,
        # Last, so it sees the run the cards above may have asked for.
        rain_loading: Rain.loading?
      }
    end

    private

    def today
      @now.to_date
    end

    # The same figures the Wallet tab leads with (issue #248): what can be withdrawn now, and what is
    # pending beside it. can_withdraw is false when there is nothing to withdraw, so Home drops its
    # Withdraw prompt (issue #249).
    def money
      withdraw_on = Wallet.paid_on(@coach, @now) - 1
      available = Wallet.available_cents(@coach, @now)
      wallet = Wallet.new(@coach, now: @now)
      {
        wallet_cents: available,
        pending_cents: Wallet.pending_earnings(@coach, @now).sum("coach_earnings.amount_cents"),
        can_withdraw: available.positive?,
        # In place of the Withdraw prompt, which names a Sunday.
        failed_line: wallet.failed_line || wallet.id_line,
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
        best_month_cents: best_month_cents,
        # Their months in the old app aren't in it, and the app says so.
        best_since_moving: !moved_on.nil?,
        # In the month of the move: "Month to date" is only what they earned since.
        old_app_line: (MoneyPage::OLD_APP_LINE if moved_on && month_start.to_date < moved_on)
      }
    end

    # Earnings of every source that count in this calendar month (Singapore; CoachEarning::COUNTS_AT). null for a coach who has never earned, so the app shows no figure, not S$0.
    def earned_cents
      return nil unless @coach.coach_earnings.exists?
      @coach.coach_earnings.counted_in(month_start...(month_start + 1.month)).sum(:amount_cents)
    end

    # What the lessons and classes still to come this month would pay (ExpectedEarnings).
    def booked_cents
      ExpectedEarnings.new(@coach, now: @now).cents(month_start...(month_start + 1.month))
    end

    # The highest total of any earlier calendar month (Singapore); null when none has earnings.
    def best_month_cents
      @coach.coach_earnings.counted_in(...month_start)
            .group(Arel.sql("date_trunc('month', #{CoachEarning::COUNTS_AT_LOCAL})"))
            .sum(:amount_cents).values.max
    end

    def moved_on = defined?(@moved_on) ? @moved_on : @moved_on = @coach.moved_on

    def month_start
      @now.beginning_of_month
    end

    def day_start
      @now.beginning_of_day
    end

    # Where today's list starts: midnight, or the start of what is still going from the evening before (11:30 pm to
    # 12:30 am), so the lesson being taught doesn't leave Home at midnight.
    def today_from
      @today_from ||= [ Lesson.where(coach_profile: @coach, status: "confirmed"), @coach.group_classes.with_students ]
                      .filter_map { _1.where(starts_at: (day_start - 1.day)...day_start).where("ends_at > ?", @now).minimum(:starts_at) }
                      .min || day_start
    end

    def todays_lessons
      Lesson.where(coach_profile: @coach, status: TODAY_STATUSES)
            .between(today_from, day_start + 1.day)
            .includes(:learner, :payer, :recurring_series, :cancellation, :weather_report, :reschedule_requests)
            .order(:starts_at)
    end

    # The first lesson that will happen on a later Singapore day, so the app can show what is next
    # when today is free. Lessons waiting for the coach are not planned yet, so they are not "next".
    def next_lesson
      return @next_lesson if defined?(@next_lesson)

      @next_lesson = Lesson.where(coach_profile: @coach, status: NEXT_STATUSES)
                           .where(starts_at: (day_start + 1.day)..)
                           .includes(:learner, :payer, :recurring_series, :cancellation, :weather_report, :reschedule_requests)
                           .order(:starts_at).first
    end

    def next_lesson_card
      LessonCard.for_list([ next_lesson ], now: @now).first if next_lesson
    end

    # The first group class with a student in it on a later day, when it comes before the next
    # lesson: Home then shows the class as what is next. nil when a lesson comes first, or when
    # there is no such class.
    def next_class_card
      group_class = @coach.group_classes.with_students.where(starts_at: (day_start + 1.day)..)
                          .includes(:sport).order(:starts_at, :id).first
      return nil if group_class.nil? || (next_lesson && next_lesson.starts_at <= group_class.starts_at)

      GroupClasses::Card.call(group_class, group_class.joined, now: @now, rain: Rain::Cards.for([ group_class ], now: @now)[group_class.id])
    end

    def requests_waiting
      Requests.waiting_count(@coach)
    end
  end
end
