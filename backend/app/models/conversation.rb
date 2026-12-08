# One chat between a coach and a person: the student, or the parent who books and pays for a child
# (spec, "Chat, 8 Dec 2026"). There is one for each coach and person, whatever the number of lessons;
# the unique index keeps it so.
class Conversation < ApplicationRecord
  # A student's message with no reply from the coach for this long puts the chat on the admin
  # panel's "not answering" list.
  NOT_ANSWERED_AFTER = 24.hours

  belongs_to :coach_profile
  belongs_to :person, class_name: "User"
  has_many :messages, dependent: :delete_all

  # The chats whose student has waited too long: waiting_since is the student's first message the
  # coach hasn't answered. A message from HiCoach staff doesn't clear it.
  scope :not_answered, ->(now) { where(waiting_since: ..(now - NOT_ANSWERED_AFTER)) }
end
