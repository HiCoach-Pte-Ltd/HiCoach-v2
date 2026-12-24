# Each time HiCoach staff changed the sign-in email of an account (Admin::EmailChanges): who, when,
# from which email to which, and the proof staff recorded. The state itself is users.email; these
# rows are never changed (question P54, waits for Joshua).
class EmailChange < ApplicationRecord
  NOTE_MAX = 500

  belongs_to :user
  belongs_to :staff, class_name: "User"

  validates :from_email, :to_email, presence: true
  validates :note, presence: true, length: { maximum: NOTE_MAX }
end
