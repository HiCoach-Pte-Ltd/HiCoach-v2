class CoachSport < ApplicationRecord
  belongs_to :coach_profile
  belongs_to :sport

  # The most an hourly rate can be, S$1,000: a typing slip, not a price.
  MAX_RATE_CENTS = 100_000

  # A coach can't set a price under the minimum charge (Decided 6 Dec 2026). The rate waits (nil) between
  # the set-up path's Sport step and its Rate step.
  validates :hourly_rate_cents, numericality: { only_integer: true, greater_than_or_equal_to: Fees::MINIMUM_CHARGE_CENTS,
                                                less_than_or_equal_to: MAX_RATE_CENTS }, allow_nil: true
  validates :sport_id, uniqueness: { scope: :coach_profile_id }
end
