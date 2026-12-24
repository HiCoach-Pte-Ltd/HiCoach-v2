module Reschedules
  # The student takes back a request to move a lesson that the coach hasn't answered (spec, "Student
  # side": decided 9 Dec 2026). The lesson stays at its booked time, the request leaves the coach's
  # Requests list (it is no longer waiting), and the student can ask for another time or cancel.
  # The other parent of the child can take it back as well (Family); the one who pays is then told.
  # Taken back already, it answers as the first time and tells nobody again. Refused: not_waiting (answered or lapsed).
  class TakeBack
    def initialize(request, by:, now:)
      @request = request
      @by = by
      @now = now
    end

    # The request, withdrawn.
    def call
      lesson = @request.lesson
      coach_id = lesson.coach_profile.user_id
      raise ArgumentError, "only the side that asked takes a request back" unless (@request.requested_by_id == coach_id) == (@by.id == coach_id)

      CoachLock.with(lesson.coach_profile) do
        @request.reload
        Family.member!(@by, lesson) unless @by.id == coach_id
        next @request if @request.status == "withdrawn"

        raise ::Requests::Refused.new("not_waiting", Copy.refusal("not_waiting")) unless @request.status == "waiting"

        @request.update!(status: "withdrawn", updated_at: @now)
        Family.tell_payer(lesson, by: @by, change: "took_back")
        @request
      end
    end
  end
end
