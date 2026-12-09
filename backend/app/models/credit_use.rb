# The part of a batch of credit that one lesson takes (spec, "Charging and credits").
#
# - reserved: the lesson is booked and holds the credit.
# - used: the lesson ended, or was cancelled with a charge.
# - returned: the lesson was cancelled free, or declined. The batch has the minutes back, with the
#   expiry it always had; the row stays as the record of what the lesson had reserved.
class CreditUse < ApplicationRecord
  STATUSES = %w[reserved used returned].freeze

  belongs_to :credit_batch
  belongs_to :lesson

  validates :status, inclusion: { in: STATUSES }
  validates :minutes, numericality: { only_integer: true, greater_than: 0 }
  validates :lesson_id, uniqueness: { scope: :credit_batch_id }

  def reserved? = status == "reserved"
  def returned? = status == "returned"
end
