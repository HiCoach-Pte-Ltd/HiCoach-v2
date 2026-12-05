class CoachSport < ApplicationRecord
  belongs_to :coach_profile
  belongs_to :sport

  validates :hourly_rate_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :sport_id, uniqueness: { scope: :coach_profile_id }
end
