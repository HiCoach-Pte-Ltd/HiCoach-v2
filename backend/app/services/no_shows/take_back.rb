module NoShows
  # The student, or a parent, takes a no-show report back, for example because the coach came late
  # (Joshua, 10 Dec 2026), while the coach hasn't answered it. The lesson goes on as booked and is
  # charged at its end, or with the next check once it has ended. The coach is told
  # (no_show_withdrawn).
  #
  # Refused (Requests::Refused): not_waiting (no report waits; a second call gets this).
  class TakeBack
    def initialize(lesson, now:)
      @lesson = lesson
      @now = now
    end

    # The NoShowReport.
    def call
      CoachLock.with(@lesson.coach_profile) do
        report = NoShowReport.waiting.find_by(lesson_id: @lesson.id)
        raise Requests::Refused.new("not_waiting", Copy.refusal("no_show_answered")) unless report

        report.update!(status: "withdrawn", answered_at: @now)
        Notify.record(user: @lesson.coach_profile.user, kind: "no_show_withdrawn", lesson: @lesson)
        report
      end
    end
  end
end
