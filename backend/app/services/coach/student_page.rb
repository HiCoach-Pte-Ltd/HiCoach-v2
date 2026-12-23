module Coach
  # One student's page (docs/superpowers/specs/2026-12-10-student-page-design.md): their card as the
  # Students tab shows it, the coach's private note, the lessons and group classes coming up and the first page of
  # history. nil when the learner is not the coach's student.
  class StudentPage
    def initialize(coach_profile, learner_id, now: Time.current)
      @coach = coach_profile
      @learner_id = learner_id
      @now = now.in_time_zone
    end

    def call
      student = StudentsOverview.new(@coach, now: @now).row_for(@learner_id)
      return nil unless student

      { student: student,
        packages_on_offer: @coach.packages.where(status: "active").exists?,
        note: self.class.note_json(@coach.student_notes.find_by(learner_id: @learner_id), now: @now),
        coming_up: LessonCard.for_list(coming_up, now: @now),
        coming_up_classes: coming_up_classes,
        history: StudentHistory.new(@coach, @learner_id, now: @now).call }
    end

    # { text, saved_on: "Thu 10 Dec" }, with the year when it isn't this year's ("Wed 10 Dec 2025"),
    # or nil with no note.
    def self.note_json(note, now:)
      return nil unless note

      saved = note.updated_at.in_time_zone
      { text: note.body, saved_on: saved.year == now.in_time_zone.year ? Copy.day(saved) : "#{Copy.day(saved)} #{saved.year}" }
    end

    private

    # The group classes they are in that aren't over, as Home and Schedule list them.
    def coming_up_classes
      places = GroupClassPlace.in_class_with(@coach).where(learner_id: @learner_id)
      classes = GroupClass.where(id: places.select(:group_class_id)).where("ends_at > ?", @now).includes(:sport).order(:starts_at, :id).to_a
      joined = GroupClasses::Card.joined_counts(classes)
      rain = Rain::Cards.for(classes, now: @now)
      classes.map { GroupClasses::Card.call(_1, joined[_1.id], now: @now, rain: rain[_1.id]) }
    end

    # Still to come, and a confirmed lesson under way until it ends.
    def coming_up
      lessons = Lesson.where(coach_profile: @coach, learner_id: @learner_id)
      lessons.where(status: Lesson::OPEN_STATUSES).where("starts_at >= ?", @now)
             .or(lessons.where(status: "confirmed").where("ends_at > ?", @now))
             .order(:starts_at, :id)
             .includes(:learner, :payer, :recurring_series, :cancellation, :weather_report, :reschedule_requests).to_a
    end
  end
end
