module Requests
  # The coach declines a booking: it is declined (no Cancellation, no penalty point; the hold is
  # released or the reserved credit goes back) and the student is told with the time they wanted
  # (Notify booking_declined), from which the student side shows the coach's other open times.
  # Refused when the booking isn't waiting (a second call changes nothing) or the deadline has passed.
  class DeclineBooking
    def initialize(coach_profile, lesson, now:)
      @coach = coach_profile
      @lesson = lesson
      @now = now
    end

    def call
      CoachLock.with(@coach) do
        @lesson.reload
        Answering.refuse_unless_waiting_booking!(@coach, @lesson, @now)
        NoticeList.answered(@coach, "booking_requested", @lesson, now: @now)

        self.class.close(@lesson)
      end
    end

    # Declines the booking and tells the student, without the answer checks: a coach holiday declines
    # the bookings in its dates this way, whatever their deadline. Run it inside the coach's lock.
    def self.close(lesson)
      lesson.update!(status: "declined")
      data = { starts_at: lesson.starts_at.in_time_zone.iso8601, ends_at: lesson.ends_at.in_time_zone.iso8601 }
      Family.told_of_answer(lesson).each { Notify.record(user: _1, kind: "booking_declined", lesson: lesson, data: data) }
      lesson
    end
  end
end
