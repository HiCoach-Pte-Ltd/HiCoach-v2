# Money a coach has earned, after fees, in integer cents. The wallet is these minus withdrawals.
class CoachEarning < ApplicationRecord
  SOURCES = %w[lesson_charge cancellation_charge package_upfront package_credit_used].freeze

  belongs_to :coach_profile
  belongs_to :lesson, optional: true
  belongs_to :withdrawal, optional: true

  validates :amount_cents, numericality: { only_integer: true }
  validates :source, inclusion: { in: SOURCES }
  validates :earned_at, presence: true
end
