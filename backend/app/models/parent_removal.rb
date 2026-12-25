# Each time HiCoach staff took a parent off a child (Admin::ParentRemovals): the child, the parent
# removed, who did it, when and why. Lessons that parent booked stay theirs; only the parent link
# goes. These rows are never changed (question P53, waits for Joshua).
class ParentRemoval < ApplicationRecord
  NOTE_MAX = 500

  belongs_to :learner
  belongs_to :parent, class_name: "User"
  belongs_to :staff, class_name: "User"

  validates :note, presence: true, length: { maximum: NOTE_MAX }
end
