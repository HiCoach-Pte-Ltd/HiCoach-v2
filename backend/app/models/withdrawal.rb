class Withdrawal < ApplicationRecord
  STATUSES = %w[requested paid].freeze

  belongs_to :coach_profile
  has_many :coach_earnings, dependent: :nullify

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :requested_at, :paid_on, presence: true
  validates :status, inclusion: { in: STATUSES }
  # What chargebacks took off it before it was paid (Payments::Chargeback).
  validates :reduced_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
end
