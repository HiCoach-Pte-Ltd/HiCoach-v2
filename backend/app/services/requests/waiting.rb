module Requests
  # What a login has asked a coach for that the coach hasn't answered: lessons, and weekly lessons, which take their
  # time every week. The booking page marks those times, and Requests::Book refuses to ask for one again.
  class Waiting
    # nil for a page seen signed out: nothing waits.
    def initialize(coach_profile, user)
      mine = { coach_profile: coach_profile, payer: user, status: "waiting_for_coach" }
      @lessons = user ? Lesson.where(**mine).to_a : []
      @series = user ? RecurringSeries.where(**mine).to_a : []
    end

    # Whether one of them takes any of this time.
    def overlaps?(starts_at, ends_at)
      minute = minute_of_day(starts_at)
      @lessons.any? { _1.starts_at < ends_at && _1.ends_at > starts_at } ||
        weekly_on(starts_at).any? { _1.start_minute < minute + ((ends_at - starts_at) / 60) && _1.start_minute + _1.duration_minutes > minute }
    end

    # Whether one of them starts then.
    def starts?(starts_at)
      @lessons.any? { _1.starts_at == starts_at } || weekly_on(starts_at).any? { _1.start_minute == minute_of_day(starts_at) }
    end

    private

    def weekly_on(starts_at) = @series.select { _1.weekday == starts_at.to_date.cwday }
    def minute_of_day(time) = time.hour * 60 + time.min
  end
end
