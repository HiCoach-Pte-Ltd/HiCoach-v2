class CoachSport < ApplicationRecord
  belongs_to :coach_profile
  belongs_to :sport

  # A coach can't set a price under the minimum charge (Decided 6 Dec 2026).
  validates :hourly_rate_cents, numericality: { only_integer: true, greater_than_or_equal_to: Fees::MINIMUM_CHARGE_CENTS }
  validates :sport_id, uniqueness: { scope: :coach_profile_id }
end
