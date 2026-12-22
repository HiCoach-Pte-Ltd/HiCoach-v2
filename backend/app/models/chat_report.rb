# Someone in a chat asked HiCoach to look at it (spec, "Chat, 8 Dec 2026": "Report" sends the chat to
# HiCoach). reported_by is the side that sent it, "coach" or "student"; the admin panel lists these.
class ChatReport < ApplicationRecord
  # Staff mark a report dealt with (spec, Decided 9 Dec 2026); the Reported list shows the open ones.
  include DealtWith

  REPORTED_BY = %w[coach student].freeze
  REASON_MAX = 500

  belongs_to :conversation
  belongs_to :reporter, class_name: "User"

  validates :reported_by, inclusion: { in: REPORTED_BY }
  validates :reason, presence: true, length: { maximum: REASON_MAX }
end
