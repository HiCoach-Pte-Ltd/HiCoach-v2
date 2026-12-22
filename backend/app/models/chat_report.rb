# Someone in a chat asked HiCoach to look at it (spec, "Chat, 8 Dec 2026": "Report" sends the chat to
# HiCoach). reported_by is the side that sent it, "coach" or "student"; the admin panel lists these.
class ChatReport < ApplicationRecord
  REPORTED_BY = %w[coach student].freeze
  REASON_MAX = 500

  belongs_to :conversation
  belongs_to :reporter, class_name: "User"
  # Staff mark a report dealt with (spec, Decided 9 Dec 2026); the Reported list shows the open ones.
  belongs_to :dealt_with_by, class_name: "User", optional: true

  scope :not_dealt_with, -> { where(dealt_with_at: nil) }
  scope :dealt_with, -> { where.not(dealt_with_at: nil) }

  validates :reported_by, inclusion: { in: REPORTED_BY }
  validates :reason, presence: true, length: { maximum: REASON_MAX }

  # True when this press marked it; false when someone already had, and their name and time stay.
  def deal_with!(staff, now:)
    with_lock do
      next false if dealt_with_at

      update!(dealt_with_at: now, dealt_with_by: staff)
    end
  end
end
