# One time a staff member opened a chat in the admin panel (spec, "Admin panel sign-in": every chat a
# staff member opens is logged: who opened it, which chat, and when). Never changed or deleted.
class ChatOpening < ApplicationRecord
  belongs_to :staff, class_name: "User"
  belongs_to :conversation

  validates :opened_at, presence: true
end
