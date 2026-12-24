# A learner on the waiting list of a full group class (spec, "The waiting list: two choices", Joshua,
# 11 Dec 2026). A weekly class has a list for each week, so a place in line is always in one class.
# First in line is the earliest row still waiting. GroupClasses::WaitingList says who is next,
# GroupClasses::GivePlaces gives or tells of the places that open.
#
# way, which the student picks and can change while in line:
# - automatic: "Join automatically". The place is theirs when one opens and they are first of these.
# - tell: "Tell me when there's a place". They are told, with nothing held, and join like anyone else.
#
# status:
# - waiting: in line.
# - given: they have the place.
# - left: they left the list.
# - missed: a place opened and their payment couldn't be taken care of, so it went to the next in line.
# - closed: the class was cancelled, or the coach hid it from them (GroupClasses::Hiding).
# - passed: the class started, no place was free for them, and they were told (GroupClasses::WaitedInVain).
#
# told_at: when they were told of the place that is open now. Empty again once the class is full
# (GroupClasses::TakePlaces), so the next place that opens is told too. Of a
# passed one: when they were told of the place every week that is free now.
class GroupClassWait < ApplicationRecord
  STATUSES = %w[waiting given left missed closed passed].freeze
  WAYS = %w[automatic tell].freeze

  belongs_to :group_class
  belongs_to :learner
  belongs_to :payer, class_name: "User"

  validates :status, inclusion: { in: STATUSES }
  validates :way, inclusion: { in: WAYS }

  scope :waiting, -> { where(status: "waiting") }
  scope :in_line, -> { order(:created_at, :id) }

  def automatic? = way == "automatic"

  # Takes these waits off the list. A wait that has ended keeps its first ending.
  def self.finish!(status, now:) = waiting.update_all(status: status, ended_at: now, updated_at: now)
end
