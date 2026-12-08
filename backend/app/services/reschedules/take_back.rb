module Reschedules
  # The student takes back a request to move a lesson that the coach hasn't answered (spec, "Student
  # side": decided 9 Dec 2026). The lesson stays at its booked time, the request leaves the coach's
  # Requests list (it is no longer waiting), and the student can ask for another time or cancel.
  # Refused: not_waiting (answered, lapsed or taken back already; a second call changes nothing).
  class TakeBack
    def initialize(request, by:, now:)
      @request = request
      @by = by
      @now = now
    end

    # The request, withdrawn.
    def call
      raise ArgumentError, "only the person who asked takes a request back" unless @request.requested_by_id == @by.id

      CoachLock.with(@request.lesson.coach_profile) do
        @request.reload
        raise ::Requests::Refused.new("not_waiting", Copy.refusal("not_waiting")) unless @request.status == "waiting"

        @request.update!(status: "withdrawn", updated_at: @now)
        @request
      end
    end
  end
end
