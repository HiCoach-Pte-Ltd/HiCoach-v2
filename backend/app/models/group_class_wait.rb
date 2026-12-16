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
# - closed: the class was cancelled, or the coach hid it from them (GroupClasses::Hiding).
#
# way (spec, "The waiting list: two choices", Joshua, 11 Dec 2026), switched at any time:
# - automatic: "Join automatically". GivePlaces gives them a place that opens, as the single list did.
# - tell: "Tell me when there's a place". They are told (told_at) and join the class themselves.
# A weekly class's list is automatic only, until its list for each week is built.
class GroupClassWait < ApplicationRecord
  include ForClassOrWeekly

  STATUSES = %w[waiting given left missed closed].freeze
  WAYS = %w[automatic tell].freeze

  belongs_to :payer, class_name: "User"

  validates :status, inclusion: { in: STATUSES }
  validates :way, inclusion: { in: WAYS }

  scope :waiting, -> { where(status: "waiting") }
  scope :automatic, -> { where(way: "automatic") }
  scope :in_line, -> { order(:created_at, :id) }

  # Takes these waits off the list. A wait that has ended keeps its first ending.
  def self.finish!(status, now:) = waiting.update_all(status: status, ended_at: now, updated_at: now)
end
