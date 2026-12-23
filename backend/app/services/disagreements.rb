# Disagreeing about a lesson (spec, "Weather reports, coach no-show and contests", Joshua, 10 and 11
# Dec 2026): the student's family or the coach says why (Write), the other side can answer once
# (Write again), and HiCoach's staff decide (Decide), or give money back later (LateGiveBack). Files are the photos and PDFs each side adds.
# Page has every sentence each side sees.
module Disagreements
  # The contest window: this long after the lesson's end time.
  HOURS = Coach::Wallet::CONTEST_HOURS

  # The cancellations each side can disagree with: the ones the other side made or answers for.
  #   student  a late cancellation "because the student asked", the weather, or a holiday, each
  #            made by the coach
  #   coach    that they didn't show up
  # Nobody disagrees with a cancellation of their own, or with one that cost nobody anything.
  STUDENT_REASONS = %w[student weather student_holiday].freeze
  COACH_REASONS = %w[coach_no_show].freeze

  # Until when this side can disagree; the lesson's end and 48 hours.
  def self.until(lesson) = lesson.ends_at + HOURS.hours

  # Whether this side ("student" or "coach") can disagree about the lesson now. A lesson that went
  # ahead: from its end. A cancelled one: from the cancellation. Not while a report still waits for
  # the coach's answer: there is nothing settled to disagree with yet.
  def self.open?(lesson, side:, now:)
    return false if lesson.disagreement || now >= self.until(lesson)

    case lesson.status
    when "confirmed", "completed" then now >= lesson.ends_at && !report_waiting?(lesson)
    when "cancelled" then can_disagree_with?(lesson.cancellation, lesson, side)
    else false
    end
  end

  # Whether this side can write now: to disagree, or to answer the other side.
  def self.writable?(lesson, side:, now:)
    lesson.disagreement ? lesson.disagreement.waits_for?(side) : open?(lesson, side: side, now: now)
  end

  # Whether this side can add files to the words it sent: until HiCoach decides.
  def self.files_addable?(lesson, side:)
    disagreement = lesson.disagreement
    !disagreement.nil? && !disagreement.decided? && disagreement.written_by?(side)
  end

  # Tells the other side of what this one (side, by) did.
  def self.tell_other_side(lesson, side:, by:, kind:)
    told = side == "coach" ? StudentHolidays.told_of(lesson) : [ lesson.coach_profile.user ]
    told.each { Notify.record(user: _1, kind: kind, lesson: lesson, data: { by: by.name }) }
  end

  # Tells both sides what HiCoach decided.
  def self.tell_decided(disagreement)
    lesson = disagreement.lesson
    [ lesson.coach_profile.user, *StudentHolidays.told_of(lesson) ].uniq.each do |user|
      Notify.record(user: user, kind: "lesson_disagreement_decided", lesson: lesson,
                    data: { outcome: disagreement.outcome, refunded_cents: disagreement.refunded_cents,
                            refunded_credit_minutes: disagreement.refunded_credit_minutes })
    end
  end

  def self.report_waiting?(lesson)
    lesson.no_show_report&.answerable? || lesson.student_weather_report&.answerable? || false
  end

  def self.can_disagree_with?(cancellation, lesson, side)
    return false unless cancellation
    return COACH_REASONS.include?(cancellation.reason) if side == "coach"

    STUDENT_REASONS.include?(cancellation.reason) && cancellation.charged? &&
      cancellation.cancelled_by_id == lesson.coach_profile.user_id
  end
  private_class_method :report_waiting?, :can_disagree_with?
end
