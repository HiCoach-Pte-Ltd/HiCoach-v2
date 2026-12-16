# A learner on the waiting list of a full group class (spec, "The waiting list: two choices", Joshua,
# 11 Dec 2026). A place in line is for one class: a weekly class has a list for each week
# (group_class_series is only on rows that ended before 16 Dec 2026, when a weekly class had one list).
# First in line is the earliest row still waiting. GroupClasses::WaitingList says who is next,
# GroupClasses::GivePlaces gives or offers them the places that open.
#
# way, which the student picks and can change at any time:
# - automatic: "Join automatically". When a place opens the first of these in line has it at once.
# - tell_me: "Tell me when there's a place". They are told, and the first to take the place has it.
# told_at: when they were last told a place is open; empty again once the class is full.
#
# - waiting: in line.
# - given: they have the place.
# - left: they left the list.
# - missed: a place opened and their payment couldn't be taken care of, so it went to the next in line.
# - closed: the class was cancelled, or the coach hid it from them (GroupClasses::Hiding).
class GroupClassWait < ApplicationRecord
  include ForClassOrWeekly

  STATUSES = %w[waiting given left missed closed].freeze
  WAYS = %w[automatic tell_me].freeze

  belongs_to :payer, class_name: "User"

  validates :status, inclusion: { in: STATUSES }
  validates :way, inclusion: { in: WAYS }

  scope :waiting, -> { where(status: "waiting") }
  scope :in_line, -> { order(:created_at, :id) }

  # A week of a weekly class has its own list, unlike what a class is hidden from (ForClassOrWeekly).
  def self.for_class(group_class) = where(group_class_id: group_class.id)
  def self.key_for(group_class) = { group_class_id: group_class.id }

  # Takes these waits off the list. A wait that has ended keeps its first ending.
  def self.finish!(status, now:) = waiting.update_all(status: status, ended_at: now, updated_at: now)

  def automatic? = way == "automatic"
end
