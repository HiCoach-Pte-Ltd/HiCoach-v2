# One class of a student's month (ClassMonth): what the student paid for it, and what the coach
# receives for it after HiCoach's fee.
#
# - kept: the class is still to come, or has just ended.
# - earned: the class is over, and the coach's money for it is in the wallet.
# - back: the coach cancelled the class, so the student gets its money back: off a later month
#   (taken_off), or to their card (refunded_at). Until then it waits.
class ClassMonthShare < ApplicationRecord
  STATUSES = %w[kept earned back].freeze

  belongs_to :class_month
  belongs_to :group_class
  # The student's place in the class. Set once the month is paid.
  belongs_to :group_class_place, optional: true
  belongs_to :taken_off, class_name: "ClassMonth", optional: true, inverse_of: :taken_off

  validates :status, inclusion: { in: STATUSES }

  scope :kept, -> { where(status: "kept") }
  scope :of_paid_months, -> { joins(:class_month).merge(ClassMonth.paid) }
  # Money that is the student's and hasn't gone back yet.
  scope :waiting_back, -> { of_paid_months.where(status: "back", taken_off_id: nil, refunded_at: nil) }
end
