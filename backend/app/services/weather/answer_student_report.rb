module Weather
  # The coach agrees to a student's weather report or says no (spec, "Weather reports, coach no-show
  # and contests", Joshua, 10 Dec 2026); a report still waiting an hour after the lesson's end is
  # accepted with no one answering (AcceptUnanswered).
  #
  # Agreed:
  # - Made before the start, and agreed before the start: the lesson is cancelled for weather, as when
  #   the coach cancels for weather (charged, the whole lesson back as credit, no penalty point).
  # - Otherwise: the lesson gets its WeatherReport, at the time the student picked, or at the start
  #   for a report made before the start, so the whole lesson comes back. The lesson stays as it is:
  #   confirmed, or completed once its end has passed, and charged in full.
  # A lesson cancelled another way while the report waited (by the coach, or a holiday) is left as it
  # is: the report closes and no one is told.
  #
  # Said no: nothing changes; the lesson is charged in full at its end, and the student can disagree.
  #
  # The student, or both parents of a child (StudentHolidays.told), are told: weather_report_accepted or
  # weather_report_declined.
  #
  # Refused (Requests::Refused): not_waiting (no report waits on the lesson: none was made, or it was
  # answered; a second call gets this and changes nothing).
  class AnswerStudentReport
    # by: the coach's login, or nil when the hour passed with no answer.
    def initialize(lesson, agree:, now:, by: nil)
      @lesson = lesson
      @agree = agree
      @now = now
      @by = by
    end

    # The StudentWeatherReport.
    def call
      CoachLock.with(@lesson.coach_profile) do
        @lesson.reload
        report = StudentWeatherReport.waiting.find_by(lesson_id: @lesson.id)
        raise Requests::Refused.new("not_waiting", Copy.refusal("weather_answered")) unless report

        if !@agree then answer(report, "declined")
        elsif StudentWeatherReport::ANSWERABLE_LESSON_STATUSES.include?(@lesson.status) then accept(report)
        else report.update!(status: "closed", answered_at: @now)
        end
        report
      end
    end

    private

    def accept(report)
      if report.before_start? && @lesson.status == "confirmed" && @now < @lesson.starts_at
        cancel_for_weather
      else
        record_report(report)
      end
      answer(report, "accepted")
    end

    # As Lessons::CancelByCoach does for weather: the coach agreed, so the coach cancelled.
    def cancel_for_weather
      decision = Cancellations::Rules.decide(lesson: @lesson, kind: "coach_weather", now: @now)
      Cancellation.create!(lesson: @lesson, reason: decision.reason, inside_window: decision.inside_window,
                           cancelled_at: @now, cancelled_by: @by)
      @lesson.update!(status: "cancelled")
      Reschedules::LapseWaiting.for_lesson(@lesson, now: @now)
    end

    def record_report(report)
      step = Weather.step_minutes_for(@lesson)
      stopped_at = report.stopped_at || @lesson.starts_at
      played = Weather.played_minutes(@lesson, stopped_at: stopped_at, step_minutes: step)
      # A report made before the start counts nothing played, whatever the step.
      played = 0 if report.before_start?
      WeatherReport.create!(lesson: @lesson, reported_by: report.reported_by, stopped_at: stopped_at, step_minutes: step,
                            played_minutes: played, unplayed_minutes: @lesson.duration_minutes - played,
                            reported_at: report.reported_at)
    end

    def answer(report, status)
      report.update!(status: status, answered_at: @now, answered_by: @by)
      kind = status == "accepted" ? "weather_report_accepted" : "weather_report_declined"
      data = { stopped_at: report.stopped_at&.in_time_zone&.iso8601, answered: !@by.nil? }
      StudentHolidays.told(@lesson.learner).each { Notify.record(user: _1, kind: kind, lesson: @lesson, data: data) }
    end
  end
end
