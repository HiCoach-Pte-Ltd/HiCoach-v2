class Cancellation < ApplicationRecord
  REASONS = %w[
    student coach weather coach_no_show no_answer_from_coach no_answer_from_student
    failed_hold series_cancelled student_holiday coach_holiday another_booking_accepted
  ].freeze
  # A coach-set student holiday counts as the student's own cancellation.
  STUDENT_REASONS = %w[student student_holiday].freeze

  belongs_to :lesson
  belongs_to :cancelled_by, class_name: "User", optional: true
  belongs_to :coach_holiday, optional: true
  belongs_to :student_holiday, optional: true
  belongs_to :waived_by, class_name: "User", optional: true

  before_validation { self.cancelled_at ||= Time.current }

  validates :reason, inclusion: { in: REASONS }
  validates :inside_window, inclusion: { in: [ true, false ] }
  validates :lesson_id, uniqueness: true

  # The student is always charged for their own cancellation, late or early.
  # A coach waiver does not undo the charge: the coach keeps the money.
  def charged?
    STUDENT_REASONS.include?(reason)
  end

  # The credit comes back when the student cancelled before the window,
  # or when the coach waived a late cancellation.
  def credit_returned?
    return false unless charged?
    !inside_window || waived_at.present?
  end
end
