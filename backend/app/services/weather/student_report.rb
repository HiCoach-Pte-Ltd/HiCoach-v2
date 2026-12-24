module Weather
  # The student, or a parent, reports weather on a lesson (spec, "Reports and contests" and "Weather
  # reports, coach no-show and contests", Joshua, 10 Dec 2026). From 1.5 hours before the lesson
  # until it starts, the report asks for a weather cancellation; from the start until the end, it
  # says when weather stopped play, at one of the times Weather.stop_times offers. The coach is told
  # (student_weather_reported) and agrees or says no (AnswerStudentReport).
  #
  # user: whoever can change the lesson (Family): the parent who pays, another parent of the child,
  # or a student with their own login. The controller finds the lesson through Family.
  #
  # Refused (Requests::Refused): not_reportable (not booked, too early, ended, weather already
  # reported, by the coach or by anyone in the family, or a no-show waiting for the coach's answer; a
  # second call gets this and changes nothing),
  # invalid_time (during the lesson, stopped_at is not one of the times offered).
  class StudentReport
    # Students can report weather from this long before the lesson starts (spec, "Reports and contests").
    MINUTES_BEFORE = 90

    # Whether weather can be reported on the lesson now. During the lesson there must be a time to
    # pick: one that leaves credit to give back (with the whole-lesson step, any time).
    def self.open?(lesson, now:)
      lesson.status == "confirmed" && now >= lesson.starts_at - MINUTES_BEFORE.minutes && now < lesson.ends_at &&
        lesson.weather_report.nil? && !StudentWeatherReport.where.not(status: "closed").exists?(lesson_id: lesson.id) && !NoShows.waiting?(lesson) &&
        # As for a no-show (NoShows::Report): sent in the last second, saved after someone disagreed.
        lesson.disagreement.nil? && (now < lesson.starts_at || stop_times(lesson, now: now).any?)
    end

    # Before the start: none, the report asks for a weather cancellation. During the lesson: the
    # times play could have stopped (Weather.stop_times), with the lesson's own step.
    def self.stop_times(lesson, now:)
      return [] if now < lesson.starts_at

      Weather.stop_times(lesson, now: now, step_minutes: Weather.step_minutes_for(lesson))
    end

    def initialize(user, lesson, stopped_at:, now:)
      @user = user
      @lesson = lesson
      @stopped_at = stopped_at
      @now = now
    end

    # The StudentWeatherReport.
    def call
      CoachLock.with(@lesson.coach_profile) do
        @lesson.reload
        raise Requests::Refused.new("not_reportable", Copy.refusal("student_not_reportable")) unless self.class.open?(@lesson, now: @now)

        stopped_at = stop_time
        # One closed when the lesson moved is used again.
        report = StudentWeatherReport.find_or_initialize_by(lesson: @lesson)
        report.update!(reported_by: @user, stopped_at: stopped_at, reported_at: @now, status: "waiting", answered_at: nil, answered_by: nil)
        Notify.record(user: @lesson.coach_profile.user, kind: "student_weather_reported", lesson: @lesson,
                      data: { stopped_at: stopped_at&.in_time_zone&.iso8601, answer_by: report.answer_by.in_time_zone.iso8601 })
        report
      end
    end

    private

    # Nil before the start; during the lesson, the time picked, which must be one of those offered.
    def stop_time
      return if @now < @lesson.starts_at

      stop = self.class.stop_times(@lesson, now: @now).find { _1[:stopped_at] == @stopped_at }
      raise Requests::Refused.new("invalid_time", Copy.refusal("invalid_time")) unless stop

      stop[:stopped_at]
    end
  end
end
