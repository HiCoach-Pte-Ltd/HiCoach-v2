# One step of a lesson's or group class's life, with its time (Joshua, 9 Dec 2026), for the admin
# panel: the lesson's history and how long people take to answer (Admin::ResponseTimes). Recorded by
# the models themselves (Lesson, Cancellation, GroupClass, GroupClassPlace), so every way a step
# happens is caught; seen by the pages that show a cancelled lesson or class. Lessons and classes
# made before 9 Dec 2026 have none.
#
#   made       a lesson asked for (user: the payer), sent as a link (user: the coach), or made
#              (data: status, created_via); a class made
#   accepted   a lesson waiting for the coach or the student became confirmed (data: from; user: who
#              answered)
#   declined   the coach declined a booking (user: the coach), or the student declined a lesson link
#              (data: reason link_declined; user: the student)
#   back_on    a cancelled lesson came back (a holiday removed or changed)
#   moved      its time changed (data: from, to; user: who said yes to the new time, or the staff who changed it)
#   cancelled  cancelled (data: reason, detail; user: who, or none when HiCoach did)
#   expired    nobody answered in time (data: reason)
#   taken      another booking took its time (data: reason)
#   withdrawn  the student took a booking back
#   joined     a student joined a class (data: learner); left: a student left it (and
#              late_charge_cents: what leaving late costs; holiday: true when a holiday gave the place up; user: who did it)
#   counted    the coach chose whether a student who left late still counts (data: learner, counts)
#   weather    weather stopped a class partway (data: stopped_at, played_minutes)
#   seen       the first time someone other than the one who cancelled opened the cancelled lesson
#              or class (user: who)
class LessonEvent < ApplicationRecord
  KINDS = %w[made accepted declined back_on moved cancelled expired taken withdrawn joined left counted weather seen].freeze
  # The kinds that end a lesson or class, after which "seen" is recorded.
  ENDING_KINDS = %w[declined cancelled expired taken withdrawn].freeze
  # Cancellation reasons that aren't anyone cancelling: the step they make.
  CANCELLATION_KINDS = { "no_answer_from_coach" => "expired", "no_answer_from_student" => "expired",
                         "another_booking_accepted" => "taken", "request_withdrawn" => "withdrawn",
                         "link_declined" => "declined" }.freeze

  belongs_to :lesson, optional: true
  belongs_to :group_class, optional: true
  belongs_to :user, optional: true

  validates :kind, inclusion: { in: KINDS }
  validate :one_subject

  scope :in_order, -> { order(:at, :created_at) }

  # record: a Lesson or a GroupClass.
  def self.record!(record, kind, at: Time.current, user: nil, data: {})
    create!(subject(record).merge(kind: kind, at: at, user: user, data: data))
  end

  def self.for(record) = where(subject(record))

  # The first time user opens record after it ended: recorded once, and never for the one who ended it.
  def self.seen!(record, user, at: Time.current)
    return unless user && record.status.in?(%w[cancelled declined])

    ending = self.for(record).where(kind: ENDING_KINDS).in_order.last
    return unless ending && ending.user_id != user.id
    return if self.for(record).where(kind: "seen", user_id: user.id).where("at >= ?", ending.at).exists?

    record!(record, "seen", at: at, user: user)
  end

  def self.subject(record)
    record.is_a?(GroupClass) ? { group_class_id: record.id, lesson_id: nil } : { lesson_id: record.id, group_class_id: nil }
  end

  private

  def one_subject
    errors.add(:base, "belongs to one lesson or one class") unless lesson_id.present? ^ group_class_id.present?
  end
end
