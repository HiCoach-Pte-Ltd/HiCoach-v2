module NoShows
  # The student, or a parent, reports that the coach didn't show up (spec, "Weather reports, coach
  # no-show and contests", Joshua, 10 Dec 2026), from 10 minutes into the lesson until it ends, and in a
  # group class for their own place, by the same rules. The coach is told (no_show_reported) and answers
  # (Answer). Nothing is charged while it waits.
  #
  # user: whoever can change the lesson or the place (Family). The controller finds it through Family, and it is asked
  # again under the coach's lock: another parent can have removed them since.
  #
  # Refused (Requests::Refused): not_reportable (not booked, too early, ended, a no-show already
  # reported and not taken back, weather reported that waits or was accepted, or its money taken already; a second
  # call gets this and changes nothing).
  class Report
    MINUTES_IN = 10

    # Whether a no-show can be reported on the Lesson or the GroupClassPlace now.
    def self.open?(subject, now:)
      occasion = ForLessonOrClass.occasion(subject)
      now >= occasion.starts_at + MINUTES_IN.minutes && now < occasion.ends_at && NoShowReport.about(subject).new.going? &&
        !weather?(subject) && !missed?(subject) && !NoShowReport.where.not(status: "withdrawn").about(subject).exists? && !settled?(subject)
    end

    # The coach reported weather, so they were there; or the student's own weather report waits. Not one made before a
    # class: the coach's silence isn't a yes to it, so whoever sent it can still say that the coach never came.
    def self.weather?(subject)
      stopped = subject.is_a?(GroupClassPlace) ? subject.group_class.weather_stopped_at : subject.weather_report
      stopped.present? || StudentWeatherReport.waiting.about(subject).any? { !_1.asks_staff? }
    end

    # Another student's report was accepted, so nobody pays for the class already.
    def self.missed?(subject) = subject.is_a?(GroupClassPlace) && subject.missed_by_coach?

    # One sent in the lesson's last second and saved after someone disagreed about it, or after the coach gave credit back:
    # the report would cancel the lesson at midnight whatever HiCoach decided, and on top of the credit.
    def self.settled?(subject) = subject.is_a?(Lesson) && (subject.disagreement || subject.credit_refund).present?
    private_class_method :weather?, :missed?, :settled?

    # The places in the same class that a report about this one counts for too: those of the same login that have no
    # report of their own, and whose money isn't taken yet. That login has no button for them while the report waits
    # (GroupClasses::Page#no_show_buttons).
    def self.also_for(place, user)
      Family.places(user).confirmed.where(group_class_id: place.group_class_id).where.not(id: place.id)
            .where.not(id: NoShowReport.where.not(status: "withdrawn").for_classes.select(:group_class_place_id))
            .where.not(id: CardPayment.where(status: "charged").where.not(group_class_place_id: nil).select(:group_class_place_id))
            .includes(:learner).sort_by { [ _1.learner.name, _1.id ] }
    end

    def initialize(user, subject, now:)
      @user = user
      @subject = subject
      @now = now
    end

    # The NoShowReport.
    def call
      coach = ForLessonOrClass.occasion(@subject).coach_profile
      asked = Time.current
      CoachLock.with(coach) do
        # The wait for the lock counts: the lesson or class may have ended, and been charged, meanwhile.
        now = @now + (Time.current - asked)
        Family.member!(@user, @subject.reload)
        raise Requests::Refused.new("not_reportable", NoShows.not_reportable(@subject)) if !self.class.open?(@subject, now: now) || charged?

        # One taken back is used again.
        report = NoShowReport.about(@subject).first_or_initialize
        report.update!(reported_by: @user, reported_at: @now, status: "waiting", answered_at: nil, answered_by: nil)
        Notify.about(@subject, user: coach.user, kind: "no_show_reported", data: { answer_by: report.answer_by.in_time_zone.iso8601 })
        report
      end
    end

    private

    def charged? = @subject.card_payments.exists?(status: "charged")
  end
end
