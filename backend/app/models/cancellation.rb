class Cancellation < ApplicationRecord
  REASONS = %w[
    student coach weather coach_no_show no_answer_from_coach no_answer_from_student
    failed_hold series_cancelled student_holiday coach_holiday another_booking_accepted week_skipped
  ].freeze

  belongs_to :lesson
  belongs_to :cancelled_by, class_name: "User", optional: true
  belongs_to :coach_holiday, optional: true
  belongs_to :student_holiday, optional: true
  belongs_to :waived_by, class_name: "User", optional: true

  before_validation { self.cancelled_at ||= Time.current }

  validates :reason, inclusion: { in: REASONS }
  validates :inside_window, inclusion: { in: [ true, false ] }
  validates :lesson_id, uniqueness: true
  # Credit a waiver gave back, in minutes (60 = 1 credit).
  validates :waived_minutes, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true

  # A student who cancels is charged, late or early. A coach-set student holiday is charged only
  # when the lesson is inside the window; outside it the lesson is cancelled free.
  # A coach waiver does not undo the charge: the coach keeps the money.
  def charged?
    reason == "student" || (reason == "student_holiday" && inside_window)
  end

  # The credit comes back when the student cancelled before the window,
  # or when the coach waived a late cancellation.
  def credit_returned?
    return false unless charged?
    !inside_window || waived_at.present?
  end
end
