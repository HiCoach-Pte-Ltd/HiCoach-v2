module Coach
  # The lessons a coach lost, why, and what each would have paid after HiCoach's fee (spec, "Earnings
  # dashboard", decided 8 Dec 2026). A lesson belongs to the month it was booked for. A lesson counts
  # once, even when its time was booked again.
  #
  #   weather   cancelled for weather, or the part of a lesson weather stopped. It counts though the
  #             lesson was charged: the student gets the time back as credit.
  #   student   the student cancelled in time, or asked to leave a week out
  #   holiday   a holiday of the student's
  #   coach     the coach cancelled, left a week out, was on holiday or didn't show up
  #   card      the student's card couldn't be held
  #   waived    the part of a late cancellation the coach gave back
  #
  # Not losses: a request or a lesson link that was never confirmed, and a late cancellation that was
  # charged. Group classes aren't counted.
  class LostLessons
    REASONS = { "weather" => "Weather", "student" => "Student cancelled in time", "holiday" => "Student's holiday",
                "coach" => "You cancelled or were away", "card" => "Card couldn't be held",
                "waived" => "Late cancellation you waived" }.freeze
    # Cancellation reasons of a booking that was never agreed.
    NEVER_BOOKED = %w[no_answer_from_coach no_answer_from_student another_booking_accepted request_withdrawn].freeze
    WEEK_REASONS = { "holiday" => "coach", "coach" => "coach", "student_holiday" => "holiday" }.freeze

    # starts_at: the lesson's time, in Singapore time. lesson_id: nil for a week left out before its
    # lesson was made.
    Lost = Data.define(:lesson_id, :starts_at, :learner, :reason, :cents) do
      def learner_name = learner.name
    end

    # The ids of these lessons that were still waiting for an answer when they were cancelled. A
    # lesson with no history (from before it was kept) counts as booked.
    def self.never_booked_ids(lessons)
      steps = LessonEvent.where(lesson_id: lessons.map(&:id), kind: %w[made accepted]).group_by(&:lesson_id)
      steps.select do |_, events|
        events.none? { _1.kind == "accepted" } && events.any? { _1.data["status"].to_s.start_with?("waiting") }
      end.keys.to_set
    end

    def initialize(coach_profile, range:)
      @coach = coach_profile
      @range = range
    end

    # Every loss in the range, the latest first.
    def call = (cancelled + stopped + weeks_left_out).select { _1.cents.positive? }.sort_by { -_1.starts_at.to_i }

    # How many lessons each side ended, whatever they were worth and whether they were charged:
    # { "student" => 2, "coach" => 0, "weather" => 2 }, weather with the lessons it stopped. 0 for none.
    def counts
      never_booked = self.class.never_booked_ids(cancelled_lessons)
      ended = cancelled_lessons.reject { never_booked.include?(_1.id) }.map { ended_by(_1.cancellation) }
      ended += stopped_lessons.map { "weather" } + unmade_weeks.map { WEEK_REASONS.fetch(_1.reason) == "coach" ? "coach" : "student" }
      ended.compact.tally.tap { _1.default = 0 }
    end

    private

    # What the coach would have received for the whole lesson: the credit it held at what an hour of
    # it was worth to the coach, and the card for the rest, after the fee.
    def value(lesson)
      uses = credit_uses.fetch(lesson.id, [])
      credit = uses.sum { hour_cents(_1.credit_batch, lesson) * _1.minutes / 60 }
      card_minutes = [ lesson.duration_minutes - uses.sum(&:minutes), 0 ].max
      credit + after_fee(Lesson.price_cents_for(lesson.rate_cents, card_minutes) + lesson.surcharge_cents)
    end

    def cancelled
      never_booked = self.class.never_booked_ids(cancelled_lessons)
      cancelled_lessons.reject { never_booked.include?(_1.id) }.filter_map do |lesson|
        reason = reason_of(lesson.cancellation)
        next unless reason

        cents = value(lesson)
        cents = cents * lesson.cancellation.waived_minutes.to_i / lesson.duration_minutes if reason == "waived"
        lost(lesson, reason, cents)
      end
    end

    # nil for one that isn't a loss. A charged one is a loss only as far as the coach waived it.
    def reason_of(cancellation)
      return "waived" if cancellation.reason.in?(%w[student student_holiday]) && cancellation.charged?

      cancellation.reason == "student_holiday" ? "holiday" : ended_by(cancellation)
    end

    # "student", "coach", "weather", "card", or nil for a booking that was never agreed.
    def ended_by(cancellation)
      case cancellation.reason
      when *NEVER_BOOKED then nil
      when "weather" then "weather"
      when "failed_hold" then "card"
      when "student", "student_holiday" then "student"
      when "coach", "coach_holiday", "coach_no_show" then "coach"
      else [ nil, @coach.user_id ].include?(cancellation.cancelled_by_id) ? "coach" : "student" # a week left out
      end
    end

    # Lessons weather stopped, for the time not played.
    def stopped
      stopped_lessons.map { lost(_1, "weather", value(_1) * _1.weather_report.unplayed_minutes / _1.duration_minutes) }
    end

    # Weeks of a weekly lesson left out before the week's lesson was made.
    def weeks_left_out
      unmade_weeks.map do |week|
        series = week.recurring_series
        cents = after_fee(Lesson.price_cents_for(series.rate_for(week.usual_starts_at), series.duration_minutes) + series.surcharge_cents)
        Lost.new(lesson_id: nil, starts_at: week.usual_starts_at.in_time_zone, learner: series.learner,
                 reason: WEEK_REASONS.fetch(week.reason), cents: cents)
      end
    end

    def unmade_weeks
      @unmade_weeks ||= read_unmade_weeks
    end

    def read_unmade_weeks
      weeks = SeriesWeek.where(status: "skipped", lesson_id: nil, reason: WEEK_REASONS.keys, usual_starts_at: @range)
                        .where(recurring_series_id: RecurringSeries.where(coach_profile: @coach).select(:id))
                        .includes(recurring_series: :learner)
      # A week whose lesson was already cancelled is counted as that lesson.
      made = Lesson.where(recurring_series_id: weeks.map(&:recurring_series_id)).pluck(:recurring_series_id, :series_usual_starts_at).to_set
      weeks.reject { made.include?([ _1.recurring_series_id, _1.usual_starts_at ]) }
    end

    def lost(lesson, reason, cents)
      Lost.new(lesson_id: lesson.id, starts_at: lesson.starts_at.in_time_zone, learner: lesson.learner, reason: reason, cents: cents)
    end

    # What an hour of the credit is worth to the coach: a package's price after the fee over its
    # hours; for credit given back for an earlier lesson, what an hour of that lesson paid.
    def hour_cents(batch, lesson)
      return batch.package_purchase.hour_cents if batch.package_purchase

      from = batch.lesson || lesson
      after_fee(from.price_cents) * 60 / from.duration_minutes
    end

    def after_fee(cents) = Fees.coach_receives_cents(cents)

    def cancelled_lessons
      @cancelled_lessons ||= lessons.where(status: "cancelled").joins(:cancellation).includes(:learner, :cancellation).to_a
    end

    def stopped_lessons
      @stopped_lessons ||= lessons.where(status: %w[confirmed completed]).joins(:weather_report)
                                  .where("weather_reports.unplayed_minutes > 0").includes(:learner, :weather_report).to_a
    end

    def lessons = Lesson.where(coach_profile: @coach, starts_at: @range)

    def credit_uses
      @credit_uses ||= CreditUse.where(lesson_id: (cancelled_lessons + stopped_lessons).map(&:id))
                                .includes(credit_batch: [ :package_purchase, :lesson ]).group_by(&:lesson_id)
    end
  end
end
