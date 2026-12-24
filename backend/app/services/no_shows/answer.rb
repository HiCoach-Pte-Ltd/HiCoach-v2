module NoShows
  # The coach agrees that they didn't show up, or says the lesson went ahead (spec, "Weather reports,
  # coach no-show and contests", Joshua, 10 Dec 2026); a report still waiting at the end of the
  # lesson's day is settled for the student with no one answering (AcceptUnanswered).
  #
  # Agreed, or left unanswered: the lesson is cancelled by the student with the reason coach_no_show.
  # Nothing is charged: the hold is let go and reserved credit goes back. No penalty point.
  # Said no: the lesson stays, and is charged in full at its end; the student can disagree.
  # In a group class one student's report is enough: agreed, or left unanswered, nobody pays for the class
  # (GroupClass#missed_by_coach?), what a paid month paid for it goes back to the card
  # (GroupClasses::Subscriptions.give_back), the other students' waiting reports are settled the same way, and
  # everyone in it, and who cancelled late, is told. Said no, that report is answered, for the reporter's other children in
  # the class too (Report.also_for): each place can then be disagreed about. Another student's report still waits.
  # A lesson cancelled another way while the report waited is left as it is: the report closes and no
  # one is told.
  #
  # The student, or both parents of a child (StudentHolidays.told_of), are told: no_show_accepted or
  # no_show_declined. A coach who didn't answer is told it was accepted too.
  #
  # Refused (Requests::Refused): not_waiting (no report waits on the lesson; a second call gets this
  # and changes nothing).
  class Answer
    # by: the coach's login, or nil when the day ended with no answer.
    # subject: the Lesson or the GroupClassPlace.
    def initialize(subject, agree:, now:, by: nil)
      @subject = subject
      @agree = agree
      @now = now
      @by = by
    end

    # The NoShowReport.
    def call
      CoachLock.with(coach) do
        @subject.reload
        report = NoShowReport.waiting.about(@subject).first
        raise Requests::Refused.new("not_waiting", Copy.refusal("no_show_answered")) unless report

        if !report.going? then report.update!(status: "closed", answered_at: @now)
        elsif @agree
          lesson? ? cancel(report) : miss_class
          answer(report, "accepted", places: lesson? ? [ @subject ] : @subject.group_class.places.paid_for.includes(:learner, :payer))
        else answer(report, "declined", places: [ @subject, *also_declined(report) ])
        end
        report
      end
    end

    private

    def lesson? = @subject.is_a?(Lesson)
    def coach = @coach ||= ForLessonOrClass.occasion(@subject).coach_profile

    def cancel(report)
      decision = Cancellations::Rules.decide(lesson: @subject, kind: "coach_no_show", now: @now)
      Cancellation.create!(lesson: @subject, reason: decision.reason, inside_window: decision.inside_window,
                           cancelled_at: @now, cancelled_by: report.reported_by)
      @subject.update!(status: "cancelled")
      Reschedules::LapseWaiting.for_lesson(@subject, now: @now)
    end

    def miss_class
      GroupClasses::Subscriptions.give_back([ @subject.group_class ], reason: "coach_no_show", now: @now)
      NoShowReport.waiting.where(group_class_place: @subject.group_class.places.where.not(id: @subject.id))
                  .update_all(status: "accepted", answered_at: @now, answered_by_id: @by&.id, updated_at: @now)
      # Nobody pays, so weather changes nothing: a student's report of it isn't asked about any more, or accepted later.
      StudentWeatherReport.waiting.where(group_class_place: @subject.group_class.places).update_all(status: "closed", answered_at: @now, updated_at: @now)
    end

    # The places the report counts for too, each with the same report and answer.
    def also_declined(report)
      return [] if lesson?

      Report.also_for(@subject, report.reported_by).each do |place|
        NoShowReport.about(place).first_or_initialize.update!(reported_by: report.reported_by, reported_at: report.reported_at, status: "declined",
                                                              answered_at: @now, answered_by: @by)
      end
    end

    # places: whose families are told, or the lesson.
    def answer(report, status, places:)
      report.update!(status: status, answered_at: @now, answered_by: @by)
      places.each do |place|
        StudentHolidays.told_about(place).each { Notify.about(place, user: _1, kind: "no_show_#{status}", data: { answered: !@by.nil? }) }
      end
      Notify.about(@subject, user: coach.user, kind: "no_show_#{status}", data: { answered: false }) unless @by
    end
  end
end
