module NoShows
  # The student, or a parent, reports that the coach didn't show up (spec, "Weather reports, coach
  # no-show and contests", Joshua, 10 Dec 2026), from 10 minutes into the lesson until it ends. The
  # coach is told (no_show_reported) and answers (Answer). Nothing is charged while it waits.
  #
  # user: whoever can change the lesson (Family). The controller finds the lesson through Family.
  #
  # Refused (Requests::Refused): not_reportable (not booked, too early, ended, a no-show already
  # reported and not taken back, or weather reported that waits or was accepted; a second call gets
  # this and changes nothing).
  class Report
    MINUTES_IN = 10

    # Whether a no-show can be reported on the lesson now.
    def self.open?(lesson, now:)
      lesson.status == "confirmed" && now >= lesson.starts_at + MINUTES_IN.minutes && now < lesson.ends_at &&
        lesson.weather_report.nil? && !Weather.student_report_waiting?(lesson) &&
        !NoShowReport.where.not(status: "withdrawn").exists?(lesson_id: lesson.id)
    end

    def initialize(user, lesson, now:)
      @user = user
      @lesson = lesson
      @now = now
    end

    # The NoShowReport.
    def call
      CoachLock.with(@lesson.coach_profile) do
        @lesson.reload
        raise Requests::Refused.new("not_reportable", Copy.refusal("no_show_not_reportable")) unless self.class.open?(@lesson, now: @now)

        # One taken back is used again.
        report = NoShowReport.find_or_initialize_by(lesson: @lesson)
        report.update!(reported_by: @user, reported_at: @now, status: "waiting", answered_at: nil, answered_by: nil)
        Notify.record(user: @lesson.coach_profile.user, kind: "no_show_reported", lesson: @lesson,
                      data: { answer_by: report.answer_by.in_time_zone.iso8601 })
        report
      end
    end
  end
end
