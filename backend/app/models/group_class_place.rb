# One student's place in a group class: who learns and who pays (a parent takes a place for each
# child who joins). Each student confirms separately (spec, "Group classes").
class GroupClassPlace < ApplicationRecord
  include WritesToCalendar

  STATUSES = %w[confirmed cancelled].freeze

  belongs_to :group_class
  belongs_to :learner
  belongs_to :payer, class_name: "User"

  validates :status, inclusion: { in: STATUSES }
  validates :learner_id, uniqueness: { scope: :group_class_id }

  scope :confirmed, -> { where(status: "confirmed") }
end
