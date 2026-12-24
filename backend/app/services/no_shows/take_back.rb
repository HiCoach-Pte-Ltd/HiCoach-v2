module NoShows
  # The student, or a parent, takes a no-show report back, for example because the coach came late
  # (Joshua, 10 Dec 2026), while the coach hasn't answered it. The lesson goes on as booked and is
  # charged at its end, or with the next check once it has ended. The coach is told
  # (no_show_withdrawn).
  #
  # Taken back already, it answers as the first time and tells nobody again. Refused (Requests::Refused): not_waiting
  # (none was made, or it was answered).
  class TakeBack
    # subject: the Lesson or the GroupClassPlace. by: whoever can change it (Family).
    def initialize(subject, by:, now:)
      @subject = subject
      @by = by
      @now = now
    end

    # The NoShowReport.
    def call
      coach = ForLessonOrClass.occasion(@subject).coach_profile
      CoachLock.with(coach) do
        Family.member!(@by, @subject.reload)
        report = NoShowReport.about(@subject).first
        next report if report&.status == "withdrawn"
        raise Requests::Refused.new("not_waiting", Copy.refusal("no_show_answered")) unless report&.waiting?

        report.update!(status: "withdrawn", answered_at: @now)
        Notify.about(@subject, user: coach.user, kind: "no_show_withdrawn")
        report
      end
    end
  end
end
