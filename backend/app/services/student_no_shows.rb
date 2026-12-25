# The coach records that the student didn't show up for a lesson (Joshua, 21 Dec 2026; spec, "Decisions
# of 21 Dec 2026", small choice 3), so no-shows can be counted in Stats. It is only a record: a student
# who doesn't turn up is charged in full anyway, so nothing about the charge, the credit or the coach's
# pay reads it, and the student and their parents are never told.
module StudentNoShows
  # The lessons a student can have missed: one that went ahead as booked. Not one that weather stopped
  # (the weather's own rules say what happened), and not one where a student's report still waits for the
  # coach or it was settled that the coach didn't show up. Nor one where the coach denied such a report, or one of
  # the weather, and HiCoach then gave money back for it: the student was there. A record on a lesson that stops
  # being one of these isn't counted or shown.
  def self.possible
    Lesson.where(status: %w[confirmed completed]).where.missing(:weather_report)
          .where.not(id: StudentWeatherReport.waiting.for_lessons.select(:lesson_id))
          .where.not(id: NoShowReport.for_lessons.where(status: %w[waiting accepted]).select(:lesson_id))
          .where.not(id: decided_for_student)
  end

  # Reported by the student, denied by the coach, and decided for the student.
  def self.decided_for_student
    refunded = Disagreement.where(side: "student", outcome: "refunded").where.not(lesson_id: nil)
    refunded.where(lesson_id: NoShowReport.for_lessons.where(status: "declined").select(:lesson_id))
            .or(refunded.where(lesson_id: StudentWeatherReport.for_lessons.where(status: "declined").select(:lesson_id))).select(:lesson_id)
  end
  private_class_method :decided_for_student

  # The recorded ones, for Stats.
  def self.recorded = possible.where.not(student_no_show_at: nil)

  def self.recorded?(lesson) = lesson.student_no_show_at.present? && possible.exists?(lesson.id)

  # From the lesson's start until its contest window closes, 48 hours after its end.
  def self.in_time?(lesson, now:) = now >= lesson.starts_at && now < Disagreements.until(lesson)

  # Whether the coach can record it now.
  def self.open?(lesson, now:)
    lesson.student_no_show_at.nil? && in_time?(lesson, now: now) && possible.exists?(lesson.id)
  end

  # Records it. Sent again, it keeps the first time. Refused: cant_record_no_show.
  def self.record(lesson, now:)
    change(lesson) do
      next if lesson.student_no_show_at
      raise Requests::Refused.new("cant_record_no_show", Copy.refusal("cant_record_no_show")) unless open?(lesson, now: now)

      lesson.update!(student_no_show_at: now)
    end
  end

  # Takes it back, for as long as it could be recorded. Nothing recorded: nothing changes. Refused:
  # cant_undo_no_show.
  def self.undo(lesson, now:)
    change(lesson) do
      next unless lesson.student_no_show_at
      raise Requests::Refused.new("cant_undo_no_show", Copy.refusal("cant_undo_no_show")) unless in_time?(lesson, now: now)

      lesson.update!(student_no_show_at: nil)
    end
  end

  def self.change(lesson)
    CoachLock.with(lesson.coach_profile) do
      lesson.reload
      yield
    end
  end
  private_class_method :change
end
