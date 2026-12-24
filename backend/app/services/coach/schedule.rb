module Coach
  # The coach's Schedule screen for a range of Singapore dates (from and to are both included):
  # lessons, group classes, holidays, Google Calendar busy time, and how many requests wait.
  class Schedule
    MAX_DAYS = 42
    DEFAULT_DAYS = 28
    LESSON_STATUSES = %w[confirmed completed waiting_for_student].freeze

    # code is the API error code: invalid_date or range_too_long.
    class InvalidRange < StandardError
      attr_reader :code

      def initialize(code)
        @code = code
        super(code)
      end
    end

    def initialize(coach_profile, from: nil, to: nil, now: Time.current)
      @coach = coach_profile
      @now = now
      @from = from || now.in_time_zone.to_date.beginning_of_week
      @to = to || @from + (DEFAULT_DAYS - 1)
      raise InvalidRange, "invalid_date" if @to < @from
      raise InvalidRange, "range_too_long" if (@to - @from).to_i + 1 > MAX_DAYS
    end

    def call
      {
        from: @from.iso8601,
        to: @to.iso8601,
        lessons: LessonCard.for_list(lessons.to_a, now: @now),
        group_classes: GroupClasses::Card.between(@coach, range_start, range_end, now: @now),
        holidays: holidays,
        busy: busy,
        calendar_connected: calendar_connected?,
        calendar_label: Copy.calendar_label(calendar, now: @now),
        busy_label: Copy.busy_label(calendar),
        requests_waiting: Requests.waiting_count(@coach)
      }
    end

    private

    def range_start = @from.in_time_zone

    # The start of the day after `to`, so the whole of the last day is in.
    def range_end = (@to + 1).in_time_zone

    def lessons
      Lesson.where(coach_profile: @coach, status: LESSON_STATUSES).between(range_start, range_end)
            .includes(:learner, :payer, :recurring_series, :cancellation, :weather_report, :reschedule_requests)
            .order(:starts_at, :id)
    end

    def holidays
      CoachHoliday.where(coach_profile: @coach).where("starts_on <= ? AND ends_on >= ?", @to, @from).order(:starts_on)
                  .map { { id: _1.id, starts_on: _1.starts_on.iso8601, ends_on: _1.ends_on.iso8601 } }
    end

    def busy
      return [] unless calendar_connected?

      @coach.user.calendar_busy_blocks.where("starts_at < ? AND ends_at > ?", range_end, range_start).order(:starts_at)
            .map { { starts_at: LessonCard.iso(_1.starts_at), ends_at: LessonCard.iso(_1.ends_at) } }
    end

    def calendar_connected? = calendar.present?

    # The coach's calendar connection, Google's or an iPhone's, read once.
    def calendar
      return @calendar if defined?(@calendar)

      @calendar = CalendarConnection.of(@coach.user)
    end
  end
end
