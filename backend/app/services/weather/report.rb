module Weather
  # The coach reports that weather stopped a lesson at one of the times Weather.stop_times offers
  # (spec, "Weather"). Records the report with the step used; the lesson stays confirmed (the card is
  # charged in full at its end and the student gets credit for the time not played), with no penalty
  # point and no calendar change. The payer is told (notification weather_reported).
  #
  # Refused (Requests::Refused): not_reportable (the lesson isn't confirmed, hasn't started, has ended
  # or already has a report; a second call gets this and changes nothing), invalid_time (stopped_at is
  # not one of the times offered).
  class Report
    def initialize(coach_profile, lesson, stopped_at:, now:)
      @coach = coach_profile
      @lesson = lesson
      @stopped_at = stopped_at
      @now = now
    end

    # The WeatherReport.
    def call
      CoachLock.with(@coach) do
        @lesson.reload
        Weather.check_open!(@lesson, now: @now)
        raise Requests::Refused.new("not_reportable", Copy.refusal("not_reportable")) if @now < @lesson.starts_at

        step = Weather.step_minutes_for(@lesson)
        stop = Weather.stop_times(@lesson, now: @now, step_minutes: step).find { _1[:stopped_at] == @stopped_at }
        raise Requests::Refused.new("invalid_time", Copy.refusal("invalid_time")) unless stop

        report = WeatherReport.create!(lesson: @lesson, reported_by: @coach.user, stopped_at: stop[:stopped_at], step_minutes: step,
                                       played_minutes: stop[:played_minutes], unplayed_minutes: stop[:unplayed_minutes], reported_at: @now)
        Notify.record(user: @lesson.payer, kind: "weather_reported", lesson: @lesson,
                      data: { stopped_at: stop[:stopped_at].in_time_zone.iso8601, played_minutes: stop[:played_minutes],
                              unplayed_minutes: stop[:unplayed_minutes] })
        report
      end
    end
  end
end
