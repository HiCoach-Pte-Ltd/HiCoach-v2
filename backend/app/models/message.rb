# A message in a conversation: text, never edited or deleted (spec, "Chat, 8 Dec 2026"). sent_by says
# whose message it is; a staff message is shown to both sides as from "HiCoach", and sender records
# which staff member wrote it. reply_seconds is set on a coach's message that answered a waiting
# student: how long they waited (Chat::AwakeTime).
class Message < ApplicationRecord
  SENT_BY = %w[coach student staff].freeze
  MAX_LENGTH = 2000
  STAFF_NAME = "HiCoach".freeze

  belongs_to :conversation
  belongs_to :sender, class_name: "User"

  validates :sent_by, inclusion: { in: SENT_BY }
  validates :body, presence: true, length: { maximum: MAX_LENGTH }
end
