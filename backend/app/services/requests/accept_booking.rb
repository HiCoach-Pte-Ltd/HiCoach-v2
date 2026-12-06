module Requests
  # The coach accepts a booking (spec, "Booking a lesson"): it is confirmed, the student is told,
  # and every other request waiting for that time is declined (DeclineCompeting). Refused when the
  # booking isn't waiting (a second call changes nothing), at or after its answer deadline, or when
  # the time is taken, held by a series or in a holiday (TimeCheck).
  class AcceptBooking
    Result = Data.define(:lesson, :declined_names)

    def initialize(coach_profile, lesson, now:)
      @coach = coach_profile
      @lesson = lesson
      @now = now
    end

    def call
      CoachLock.with(@coach) do
        @lesson.reload
        Answering.refuse_unless_waiting_booking!(@coach, @lesson, @now)
        TimeCheck.refuse_unless_free!(@coach, @lesson.starts_at, @lesson.ends_at, except_lesson: @lesson)

        @lesson.update!(status: "confirmed")
        Notify.record(user: @lesson.payer, kind: "booking_accepted", lesson: @lesson,
                      data: { starts_at: @lesson.starts_at.in_time_zone.iso8601, ends_at: @lesson.ends_at.in_time_zone.iso8601 })
        declined = DeclineCompeting.call(@coach, starts_at: @lesson.starts_at, ends_at: @lesson.ends_at, except: @lesson, now: @now)
        Result.new(lesson: @lesson, declined_names: declined)
      end
    end
  end
end
