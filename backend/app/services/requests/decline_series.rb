module Requests
  # The coach declines a series request: it is declined whole (no Cancellation, no penalty point),
  # with any lesson already made with it, and the student is told with the first time they wanted
  # (Notify series_declined), from which the student side shows the coach's other open times.
  # Refused when the series isn't waiting (a second call changes nothing) or its first lesson's
  # answer deadline has passed.
  class DeclineSeries
    def initialize(coach_profile, series, now:)
      @coach = coach_profile
      @series = series
      @now = now
    end

    def call
      CoachLock.with(@coach) do
        @series.reload
        Answering.refuse("not_waiting") unless Coach::Requests.waiting_series(@coach).exists?(id: @series.id)
        Answering.refuse_if_late!(@series.answer_by, @now)
        NoticeList.answered(@coach, "series_requested", @series, now: @now)

        @series.update!(status: "declined")
        @series.lessons.waiting_for_coach.each { _1.update!(status: "declined") }
        starts_at = @series.first_starts_at
        Notify.record(user: @series.payer, kind: "series_declined", series: @series,
                      data: { starts_at: starts_at.iso8601, ends_at: (starts_at + @series.duration_minutes.minutes).iso8601 })
        @series
      end
    end
  end
end
