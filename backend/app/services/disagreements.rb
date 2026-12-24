# Disagreeing about a lesson (spec, "Weather reports, coach no-show and contests", Joshua, 10 and 11
# Dec 2026): the student's family or the coach says why (Write), the other side can answer once
# (Write again), and HiCoach's staff decide (Decide), or give money back later (LateGiveBack). Files are the photos and PDFs each side adds.
# Page has every sentence each side sees.
#
# lesson can be a student's place in a group class instead (GroupClassPlace; Joshua, 9 Dec 2026: "everything else
# should just follow the same rules as a normal lesson"), also one nobody reported during the class (M227). What is
# decided moves the money of that place alone.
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
    return place_open?(lesson, side, now) if lesson.is_a?(GroupClassPlace)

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
    told = side == "coach" ? StudentHolidays.told_about(lesson) : [ lesson.coach_profile.user ]
    told.each { Notify.about(lesson, user: _1, kind: kind, data: { by: by.name }) }
  end

  # What sending is refused with (Requests::Refused): a class is named as one.
  def self.refused(code, lesson)
    Requests::Refused.new(code, Copy.refusal(lesson.is_a?(GroupClassPlace) ? "class_#{code}" : code))
  end

  # A place in a class. Its student's report was answered "I was there": either side from the class's end. The coach
  # agreed, or never answered: the coach alone, at once, as for a cancelled lesson. Nobody reported during the class,
  # or they took it back: the student alone, from its end. The coach is paid for it and has nothing to disagree with. Not
  # while another student's report waits, which can still mean that nobody pays for the class.
  def self.place_open?(place, side, now)
    return false unless place.status == "confirmed" && place.group_class.status == "open"

    case place.no_show_report&.status
    # Nothing is charged for it when another student's report was accepted since.
    when "declined" then now >= place.ends_at && !place.missed_by_coach?
    when "accepted" then side == "coach"
    when nil, "withdrawn" then side == "student" && now >= place.ends_at && !place.missed_by_coach? && !class_waiting?(place.group_class)
    else false
    end
  end

  # Tells both sides what HiCoach decided.
  def self.tell_decided(disagreement)
    subject = disagreement.subject
    [ subject.coach_profile.user, *StudentHolidays.told_about(subject) ].uniq.each do |user|
      Notify.about(subject, user: user, kind: "lesson_disagreement_decided",
                            data: { outcome: disagreement.outcome, refunded_cents: disagreement.refunded_cents,
                                    refunded_credit_minutes: disagreement.refunded_credit_minutes })
    end
  end

  def self.report_waiting?(lesson)
    lesson.no_show_report&.answerable? || lesson.student_weather_report&.answerable? || false
  end

  # What the class's charges wait for (GroupClasses::Settle).
  def self.class_waiting?(group_class) = group_class.waiting_no_shows.any? || !group_class.waiting_weather_report.nil?

  def self.can_disagree_with?(cancellation, lesson, side)
    return false unless cancellation
    return COACH_REASONS.include?(cancellation.reason) if side == "coach"

    STUDENT_REASONS.include?(cancellation.reason) && cancellation.charged? &&
      cancellation.cancelled_by_id == lesson.coach_profile.user_id
  end
  private_class_method :place_open?, :class_waiting?, :report_waiting?, :can_disagree_with?
end
