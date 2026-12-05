module Coach
  # The one shape a lesson takes in every coach endpoint (Home, Schedule, Requests...).
  # Times are ISO 8601 Singapore time, e.g. "2026-12-12T09:00:00+08:00".
  class LessonCard
    def self.call(lesson)
      new(lesson).call
    end

    def initialize(lesson)
      @lesson = lesson
    end

    def call
      {
        id: @lesson.id,
        starts_at: iso(@lesson.starts_at),
        ends_at: iso(@lesson.ends_at),
        learner_name: @lesson.learner.name,
        payer_name: payer_name,
        location_name: @lesson.location_name,
        private_note: @lesson.coach_private_note.presence,
        status: @lesson.status,
        late_cancellation: late_cancellation?,
        series: series,
        reschedule: reschedule
      }
    end

    private

    def iso(time)
      time.in_time_zone.iso8601
    end

    # Named only when someone other than the learner pays (a parent).
    def payer_name
      @lesson.payer.name unless @lesson.learner.user_id == @lesson.payer_id
    end

    def late_cancellation?
      cancellation = @lesson.cancellation
      cancellation.present? && cancellation.inside_window && cancellation.charged?
    end

    def series
      { weekday: @lesson.recurring_series.weekday } if @lesson.recurring_series
    end

    # The proposed new time while a request is waiting for an answer.
    def reschedule
      request = @lesson.reschedule_requests.select { _1.status == "waiting" }.max_by(&:created_at)
      return unless request

      { new_starts_at: iso(request.new_starts_at), new_ends_at: iso(request.new_ends_at) }
    end
  end
end
