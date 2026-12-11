# A learner on the waiting list of a full group class (spec, "The waiting list", Joshua, 11 Dec 2026):
# of a one-off class, or of a weekly class as a whole (group_class_series). First in line is the
# earliest row still waiting. GroupClasses::WaitingList says who is next, GroupClasses::GivePlaces
# gives them the places that open.
#
# - waiting: in line.
# - given: they have the place, or a place every week. Someone given one week of a weekly class stays
#   in line for the rest.
# - left: they left the list.
# - missed: a place opened and their payment couldn't be taken care of, so it went to the next in line.
# - closed: the class was cancelled.
class GroupClassWait < ApplicationRecord
  STATUSES = %w[waiting given left missed closed].freeze

  belongs_to :group_class, optional: true
  belongs_to :group_class_series, optional: true
  belongs_to :learner
  belongs_to :payer, class_name: "User"

  validates :status, inclusion: { in: STATUSES }
  validate { errors.add(:base, "is for a class or a weekly class") unless [ group_class_id, group_class_series_id ].one? }

  scope :waiting, -> { where(status: "waiting") }
  scope :in_line, -> { order(:created_at, :id) }

  # The list a class belongs to: a week of a weekly class shares the weekly class's.
  def self.for_class(group_class)
    where(group_class.weekly? ? { group_class_series_id: group_class.group_class_series_id } : { group_class_id: group_class.id })
  end

  # Takes these waits off the list. A wait that has ended keeps its first ending.
  def self.finish!(status, now:) = waiting.update_all(status: status, ended_at: now, updated_at: now)
end
