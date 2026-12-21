class CoachSport < ApplicationRecord
  belongs_to :coach_profile
  belongs_to :sport

  # The most an hourly rate can be, S$1,000: a typing slip, not a price.
  MAX_RATE_CENTS = 100_000

  # The hourly rates a coach can set now. A coach can't set a price under the minimum charge (Decided 6 Dec
  # 2026), which is the lowest card payment of the fee in force (Fees::Sums#minimum_charge_cents).
  def self.rate_range = (Fees.now.minimum_charge_cents..MAX_RATE_CENTS)

  # The rate waits (nil) between the set-up path's Sport step and its Rate step. Checked when it is set: a
  # rate from before a fee change stays, and its lessons are raised to the lowest payment when they are paid.
  validates :hourly_rate_cents, numericality: { only_integer: true, greater_than_or_equal_to: ->(_) { rate_range.min },
                                                less_than_or_equal_to: MAX_RATE_CENTS }, allow_nil: true,
                                if: :hourly_rate_cents_changed?
  validates :sport_id, uniqueness: { scope: :coach_profile_id }
end
