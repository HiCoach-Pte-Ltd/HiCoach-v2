# Each time HiCoach staff changed the sign-in email of an account (Admin::EmailChanges): who, when,
# from which email to which, and the proof staff recorded. The state itself is users.email; these
# rows are never changed (question P54, waits for Joshua).
class EmailChange < ApplicationRecord
  NOTE_MAX = 500
  # How long a record is kept before Retention deletes it, such as 2.years. nil keeps all of them: how long is Joshua's to
  # say (P54), and docs/data-retention.md needs a row with the same time.
  KEPT_FOR = nil

  belongs_to :user
  belongs_to :staff, class_name: "User"

  validates :from_email, :to_email, presence: true
  validates :note, presence: true, length: { maximum: NOTE_MAX }
end
