module NoShows
  # The coach agrees that they didn't show up, or says the lesson went ahead (spec, "Weather reports,
  # coach no-show and contests", Joshua, 10 Dec 2026); a report still waiting at the end of the
  # lesson's day is settled for the student with no one answering (AcceptUnanswered).
  #
  # Agreed, or left unanswered: the lesson is cancelled by the student with the reason coach_no_show.
  # Nothing is charged: the hold is let go and reserved credit goes back. No penalty point.
  # Said no: the lesson stays, and is charged in full at its end; the student can disagree.
  # A lesson cancelled another way while the report waited is left as it is: the report closes and no
  # one is told.
  #
  # The student, or both parents of a child (StudentHolidays.told), are told: no_show_accepted or
  # no_show_declined. A coach who didn't answer is told it was accepted too.
  #
  # Refused (Requests::Refused): not_waiting (no report waits on the lesson; a second call gets this
  # and changes nothing).
  class Answer
    # by: the coach's login, or nil when the day ended with no answer.
    def initialize(lesson, agree:, now:, by: nil)
      @lesson = lesson
      @agree = agree
      @now = now
      @by = by
    end

    # The NoShowReport.
    def call
      CoachLock.with(@lesson.coach_profile) do
        @lesson.reload
        report = NoShowReport.waiting.find_by(lesson_id: @lesson.id)
        raise Requests::Refused.new("not_waiting", Copy.refusal("no_show_answered")) unless report

        if @lesson.status != "confirmed" then report.update!(status: "closed", answered_at: @now)
        elsif @agree
          cancel(report)
          answer(report, "accepted")
        else answer(report, "declined")
        end
        report
      end
    end

    private

    def cancel(report)
      decision = Cancellations::Rules.decide(lesson: @lesson, kind: "coach_no_show", now: @now)
      Cancellation.create!(lesson: @lesson, reason: decision.reason, inside_window: decision.inside_window,
                           cancelled_at: @now, cancelled_by: report.reported_by)
      @lesson.update!(status: "cancelled")
      Reschedules::LapseWaiting.for_lesson(@lesson, now: @now)
    end

    def answer(report, status)
      report.update!(status: status, answered_at: @now, answered_by: @by)
      told = StudentHolidays.told(@lesson.learner).to_a
      told += [ @lesson.coach_profile.user ] unless @by
      told.each { Notify.record(user: _1, kind: "no_show_#{status}", lesson: @lesson, data: { answered: !@by.nil? }) }
    end
  end
end
