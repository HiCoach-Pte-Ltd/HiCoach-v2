module Reschedules
  # The other side answers a reschedule request (spec, "Rescheduling"): the coach answers a
  # student's request, the student a coach's. Accepting moves the lesson to the new time (a series
  # lesson's week is then recorded as moved, reason coach_choice, so the series' hold follows it)
  # and declines every other request waiting for the new time. Declining leaves the lesson where it
  # is. Either way the side that asked is told. Refused when the request isn't waiting or its lesson
  # isn't open (a second call changes nothing), at or after its answer deadline, and, to accept,
  # when the new time is taken, held by a series or in a holiday.
  class Answer
    # The learners whose waiting requests an accept declined (DeclineCompeting); [] until then.
    attr_reader :declined_names

    def initialize(request, by:, accept:, now:)
      @declined_names = []
      @request = request
      @by = by
      @accept = accept
      @now = now
    end

    # The lesson.
    def call
      lesson = @request.lesson
      CoachLock.with(lesson.coach_profile) do
        @request.reload
        lesson.reload
        raise ArgumentError, "only this_lesson requests are answered here" unless @request.scope == "this_lesson"
        raise ArgumentError, "only the other side answers a reschedule request" unless @by == answering_side(lesson)

        refuse("not_waiting") unless @request.status == "waiting" && Lesson::OPEN_STATUSES.include?(lesson.status)
        ::Requests::Answering.refuse_if_late!(@request.answer_by, @now)

        @accept ? accept(lesson) : decline
        Notify.record(user: @request.requested_by, kind: @accept ? "reschedule_accepted" : "reschedule_declined",
                      lesson: lesson, series: lesson.recurring_series,
                      data: { starts_at: @request.new_starts_at.in_time_zone.iso8601, ends_at: @request.new_ends_at.in_time_zone.iso8601 })
        lesson
      end
    end

    private

    # The coach answers the payer's request; the payer answers the coach's.
    def answering_side(lesson)
      coach_user = lesson.coach_profile.user
      @request.requested_by_id == coach_user.id ? lesson.payer : coach_user
    end

    def accept(lesson)
      starts_at, ends_at = @request.new_starts_at, @request.new_ends_at
      ::Requests::TimeCheck.refuse_unless_free!(lesson.coach_profile, starts_at, ends_at, except_lesson: lesson)

      lesson.move_to!(starts_at, ends_at)
      record_moved_week(lesson) if lesson.recurring_series
      @request.update!(status: "accepted", answered_at: @now, answered_by: @by)
      @declined_names = ::Requests::DeclineCompeting.call(lesson.coach_profile, starts_at: starts_at, ends_at: ends_at, except: [ @request, lesson ], now: @now)
    end

    def decline
      @request.update!(status: "declined", answered_at: @now, answered_by: @by)
    end

    def record_moved_week(lesson)
      week = SeriesWeek.find_or_initialize_by(recurring_series: lesson.recurring_series, usual_starts_at: lesson.series_usual_starts_at)
      week.update!(status: "moved", reason: "coach_choice", starts_at: lesson.starts_at, ends_at: lesson.ends_at, lesson: lesson)
    end

    def refuse(code)
      raise ::Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
