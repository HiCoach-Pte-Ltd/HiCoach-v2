module Reschedules
  # The coach proposes a new time for one of their lessons (spec, "Rescheduling"): a waiting
  # reschedule request the student answers (Answer), and the student is told. The lesson keeps its
  # time until then; if nobody answers in time the request lapses and the lesson goes ahead as booked.
  # Only a time the picker offers as free can be sent (RescheduleOptions). Refused: invalid_scope (a
  # series change comes with slice 2, Task 10), not_reschedulable (not confirmed, or started),
  # reschedule_waiting (a request from either side already waits on the lesson, so a second call
  # changes nothing) and slot_not_offered.
  class Propose
    SCOPES = Coach::RescheduleOptions::SCOPES

    # starts_at: the new start (a Time, or nil when the app sent none it could read).
    def initialize(coach_profile, lesson, starts_at:, scope: "this_lesson", now:)
      @coach = coach_profile
      @lesson = lesson
      @starts_at = starts_at
      @scope = scope.presence || "this_lesson"
      @now = now
    end

    # The waiting RescheduleRequest.
    def call
      refuse("invalid_scope") unless SCOPES.include?(@scope)

      CoachLock.with(@coach) do
        @lesson.reload
        Coach::RescheduleOptions.refuse_unless_reschedulable!(@lesson, @now)
        refuse("reschedule_waiting") if @lesson.reschedule_requests.exists?(status: "waiting")
        refuse("slot_not_offered") unless @starts_at && Coach::RescheduleOptions.offered?(@coach, @lesson, @starts_at, now: @now)

        ends_at = @starts_at + @lesson.duration_minutes.minutes
        request = RescheduleRequest.create!(lesson: @lesson, requested_by: @coach.user, scope: @scope, status: "waiting",
                                            new_starts_at: @starts_at, new_ends_at: ends_at, created_at: @now)
        Notify.record(user: @lesson.payer, kind: "reschedule_proposed", lesson: @lesson, series: @lesson.recurring_series,
                      data: { starts_at: iso(@starts_at), ends_at: iso(ends_at) })
        request
      end
    end

    private

    def iso(time) = Coach::LessonCard.iso(time)

    def refuse(code)
      raise ::Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
