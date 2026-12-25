module Weather
  # The student, or a parent, reports weather on a lesson (spec, "Reports and contests" and "Weather
  # reports, coach no-show and contests", Joshua, 10 Dec 2026). From 1.5 hours before the lesson
  # until it starts, the report asks for a weather cancellation; from the start until the end, it
  # says when weather stopped play, at one of the times Weather.stop_times offers. The coach is told
  # (student_weather_reported) and agrees or says no (AnswerStudentReport).
  #
  # In a group class a student reports it for their place, by the same rules, and the coach's answer is for everybody
  # in it. While one report on the class waits, nobody else makes another.
  #
  # user: whoever can change the lesson or the place (Family): the parent who pays, another parent of the child,
  # or a student with their own login. The controller finds it through Family. subject: the Lesson or GroupClassPlace.
  #
  # Refused (Requests::Refused): not_reportable (not booked, too early, ended, weather already
  # reported, by the coach or by anyone in the family, or a no-show waiting for the coach's answer; a
  # second call gets this and changes nothing),
  # invalid_time (during the lesson, stopped_at is not one of the times offered).
  class StudentReport
    # Students can report weather from this long before the lesson starts (spec, "Reports and contests").
    MINUTES_BEFORE = 90

    # Whether weather can be reported on the lesson, or for the place in a class, now. During it there must be a time
    # to pick: one that leaves some of it not played (with the whole-lesson step, any time).
    def self.open?(subject, now:)
      occasion = ForLessonOrClass.occasion(subject)
      now >= occasion.starts_at - MINUTES_BEFORE.minutes && now < occasion.ends_at && StudentWeatherReport.about(subject).new.going? &&
        !weather?(subject) && !StudentWeatherReport.about(subject).where.not(status: "closed").exists? && !NoShows.waiting?(subject) &&
        # As for a no-show (NoShows::Report): sent in the last second, saved after someone disagreed, or after the coach
        # gave credit back, which the report would give a second time.
        subject.try(:disagreement).nil? && subject.try(:credit_refund).nil? && (now < occasion.starts_at || stop_times(occasion, now: now).any?)
    end

    # Weather is recorded already, or in a class another student's report of it waits.
    def self.weather?(subject)
      return subject.weather_report.present? if subject.is_a?(Lesson)

      subject.group_class.weather_stopped_at.present? || subject.group_class.waiting_weather_report.present? || subject.missed_by_coach?
    end
    private_class_method :weather?

    # Before the start: none, the report asks for a weather cancellation. During the lesson: the
    # times play could have stopped (Weather.stop_times), with the lesson's own step.
    def self.stop_times(lesson, now:)
      return [] if now < lesson.starts_at

      Weather.stop_times(lesson, now: now, step_minutes: Weather.step_minutes_for(lesson))
    end

    def initialize(user, subject, stopped_at:, now:)
      @user = user
      @subject = subject
      @occasion = ForLessonOrClass.occasion(subject)
      @stopped_at = stopped_at
      @now = now
    end

    # The StudentWeatherReport.
    def call
      CoachLock.with(@occasion.coach_profile) do
        Family.member!(@user, @subject.reload)
        @occasion.reload
        unless self.class.open?(@subject, now: @now)
          raise Requests::Refused.new("not_reportable", Copy.refusal(@subject.is_a?(Lesson) ? "student_not_reportable" : "student_class_not_reportable"))
        end

        stopped_at = stop_time
        # One that closed, as when the lesson moved, is used again.
        report = StudentWeatherReport.about(@subject).first_or_initialize
        report.update!(reported_by: @user, stopped_at: stopped_at, reported_at: @now, status: "waiting", answered_at: nil)
        Notify.about(@subject, user: @occasion.coach_profile.user, kind: "student_weather_reported",
                     data: { stopped_at: stopped_at&.in_time_zone&.iso8601, answer_by: report.answer_by.in_time_zone.iso8601 })
        report
      end
    end

    private

    # Nil before the start; during the lesson, the time picked, which must be one of those offered.
    def stop_time
      return if @now < @occasion.starts_at

      stop = self.class.stop_times(@occasion, now: @now).find { _1[:stopped_at] == @stopped_at }
      raise Requests::Refused.new("invalid_time", Copy.refusal("invalid_time")) unless stop

      stop[:stopped_at]
    end
  end
end
