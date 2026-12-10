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
        today: { date: today.iso8601, lessons: LessonCard.for_list(todays_lessons.to_a, now: @now),
                 group_classes: GroupClasses::Card.between(@coach, day_start, day_start + 1.day, now: @now),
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
    # each at what the coach would receive: the card's part after the fee, its distance charge
    # included, and the credit it holds at what that credit will put in the wallet (a "Paid per
    # lesson" package's share; nothing for credit that was paid upfront or given back).
    # Group classes add what the students who have joined would pay.
    def booked_cents
      booked_lesson_cents + booked_class_cents
    end

    def booked_lesson_cents
      lessons = Lesson.where(coach_profile: @coach, status: "confirmed", starts_at: month_start...(month_start + 1.month))
                      .where("ends_at > ?", @now).includes(:payer).to_a
      credit = LessonCredit.for(lessons, now: @now)
      lessons.sum do |lesson|
        card_cents = Lessons::Payment.new(lesson, now: @now).card_cents
        (card_cents.positive? ? Fees.coach_receives_cents(card_cents) : 0) + credit.dig(lesson.id, :wallet_cents).to_i
      end
    end

    # The highest total of any earlier calendar month (Singapore); null when none has earnings.
    def best_month_cents
      @coach.coach_earnings.where(earned_at: ...month_start)
            .group(Arel.sql("date_trunc('month', earned_at AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore')"))
            .sum(:amount_cents).values.max
    end

    # Group classes later this month that would run as they stand: each student in one pays the
    # rate for the number who have joined, so a class counts that many payments, each after the fee.
    # A class with fewer students than it needs counts nothing: it is cancelled the night before
    # unless more join.
    def booked_class_cents
      classes = @coach.group_classes.with_students.where(starts_at: month_start...(month_start + 1.month))
                      .where("ends_at > ?", @now).to_a
      joined = GroupClasses::Card.joined_counts(classes)
      classes.sum do |group_class|
        students = joined[group_class.id]
        next 0 if students < group_class.min_students

        price = Lesson.price_cents_for(group_class.rate_card.for(students), group_class.duration_minutes)
        Fees.coach_receives_cents(price) * students
      end
    end

    def month_start
      @now.beginning_of_month
    end

    def day_start
      @now.beginning_of_day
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
      return @next_lesson if defined?(@next_lesson)

      @next_lesson = Lesson.where(coach_profile: @coach, status: NEXT_STATUSES)
                           .where(starts_at: (day_start + 1.day)..)
                           .includes(:learner, :payer, :recurring_series, :cancellation, :reschedule_requests)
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

      GroupClasses::Card.call(group_class, group_class.joined, rain: Rain::Cards.for([ group_class ], now: @now)[group_class.id])
    end

    def requests_waiting
      Requests.waiting_count(@coach)
    end
  end
end
