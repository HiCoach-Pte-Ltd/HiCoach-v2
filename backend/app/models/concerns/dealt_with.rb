# A report staff mark as dealt with (ChatReport, ProfileReport): who and when are kept, and the first press wins.
module DealtWith
  extend ActiveSupport::Concern

  included do
    belongs_to :dealt_with_by, class_name: "User", optional: true

    scope :not_dealt_with, -> { where(dealt_with_at: nil) }
    scope :dealt_with, -> { where.not(dealt_with_at: nil) }
  end

  # True when this press marked it; false when someone already had, and their name and time stay.
  def deal_with!(staff, now:)
    with_lock do
      next false if dealt_with_at

      update!(dealt_with_at: now, dealt_with_by: staff)
    end
  end
end
