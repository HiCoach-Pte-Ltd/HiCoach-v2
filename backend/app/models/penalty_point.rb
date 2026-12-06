# A coach's penalty point: one per lesson, for cancelling it (or setting a holiday over it) less
# than 24 hours before it starts. Hiding from search at 5 points and the 14-day reset are worked
# out from these rows by the search slice.
class PenaltyPoint < ApplicationRecord
  REASONS = %w[cancelled_within_24_hours holiday_within_24_hours].freeze

  belongs_to :coach_profile
  belongs_to :lesson

  before_validation { self.given_at ||= Time.current }

  validates :reason, inclusion: { in: REASONS }
  validates :lesson_id, uniqueness: true
end
