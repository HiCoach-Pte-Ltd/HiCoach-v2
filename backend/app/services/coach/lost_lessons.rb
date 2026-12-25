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
  #   card      the student's payment couldn't be held
  #   account   HiCoach cancelled it: an account was switched off, the student's or the coach's own
  #             (SwitchedOff). The words don't say so: "Cancelled by HiCoach".
  #   waived    the part of a late cancellation the coach gave back
  #
  # Not losses: a request or a lesson link that was never confirmed, a late cancellation that was charged,
  # and a lesson cancelled in the old app (over_in_v1_ids). Group classes aren't counted.
  class LostLessons
    REASONS = { "weather" => "Weather", "student" => "Student cancelled in time", "holiday" => "Student's holiday",
                "coach" => "You cancelled or were away", "card" => "Payment couldn't be held",
                "account" => SwitchedOff::SHORT,
                "waived" => "Late cancellation you waived" }.freeze
    # What "Earnings" says under a reason that counts time the coach is paid for all the same.
    STILL_PAID = "This time counts even when the lesson is paid for: the student then gets it back as credit, and you teach it again for no new pay.".freeze
    NOTES = { "weather" => STILL_PAID, "waived" => STILL_PAID }.freeze
    # Cancellation reasons of a booking that was never agreed.
    NEVER_BOOKED = %w[no_answer_from_coach no_answer_from_student another_booking_accepted request_withdrawn link_declined].freeze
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

    # The ids of these lessons that the old app ended before the move: cancelled there, or their time had
    # come. One that moved while still to come is v2's own from then on.
    def self.over_in_v1_ids(lessons)
      moved = V1Import.where(v2_table: "lessons", v2_id: lessons.map(&:id)).pluck(:v2_id, :created_at).to_h
      lessons.select { moved.key?(_1.id) && (_1.cancellation&.cancelled_at || _1.starts_at) < moved[_1.id] }.to_set(&:id)
    end

    # weather_only: call has only what weather took, and nothing else is read.
    def initialize(coach_profile, range:, weather_only: false)
      @coach = coach_profile
      @range = range
      @weather_only = weather_only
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

    # What the coach would have received for the whole lesson.
    def value(lesson) = worth.cents(lesson)
    def worth = @worth ||= LessonWorth.new(cancelled_lessons + stopped_lessons)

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

    # "student", "coach", "weather", "card", "account", or nil for a booking that was never agreed.
    def ended_by(cancellation)
      case cancellation.reason
      when *NEVER_BOOKED then nil
      when "weather" then "weather"
      when "failed_hold", "series_cancelled" then "card" # the weekly lesson ended because its card kept failing
      when SwitchedOff::REASON then "account"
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
        price = ::PromoCodes::Price.week_cents(series, week.usual_starts_at, series.duration_minutes, coach: true) + series.surcharge_cents
        cents = Series::Extend.fee_for(week.usual_starts_at).coach_receives_cents(price)
        Lost.new(lesson_id: nil, starts_at: week.usual_starts_at.in_time_zone, learner: series.learner,
                 reason: WEEK_REASONS.fetch(week.reason), cents: cents)
      end
    end

    def unmade_weeks
      @unmade_weeks ||= @weather_only ? [] : read_unmade_weeks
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

    def cancelled_lessons
      @cancelled_lessons ||= begin
        found = lessons.where(status: "cancelled").joins(:cancellation).includes(:learner, :cancellation)
        found = found.where(cancellations: { reason: "weather" }) if @weather_only
        found = found.to_a
        over_in_v1 = self.class.over_in_v1_ids(found)
        found.reject { over_in_v1.include?(_1.id) }
      end
    end

    def stopped_lessons
      @stopped_lessons ||= lessons.where(status: %w[confirmed completed]).joins(:weather_report)
                                  .where("weather_reports.unplayed_minutes > 0").includes(:learner, :weather_report).to_a
    end

    def lessons = Lesson.where(coach_profile: @coach, starts_at: @range)
  end
end
