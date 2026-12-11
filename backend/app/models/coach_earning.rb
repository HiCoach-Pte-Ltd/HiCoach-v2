# Money a coach has earned, after fees, in integer cents. The wallet is these minus withdrawals.
# A chargeback is an earning below zero, the disputed amount the student's bank took back, and
# chargeback_returned puts it back when the dispute is won or dropped (Payments::Chargeback); both
# belong to their CardDispute. A refund is below zero too: what HiCoach gave back to the student after
# a disagreement (Disagreements::GiveBack). Package money belongs to its PackagePurchase (Packages::Earn).
class CoachEarning < ApplicationRecord
  SOURCES = %w[lesson_charge cancellation_charge package_upfront package_credit_used package_credit_expired chargeback chargeback_returned
               refund].freeze

  belongs_to :coach_profile
  belongs_to :lesson, optional: true
  belongs_to :withdrawal, optional: true
  belongs_to :card_dispute, optional: true
  belongs_to :package_purchase, optional: true

  validates :amount_cents, numericality: { only_integer: true }
  validates :source, inclusion: { in: SOURCES }
  validates :earned_at, presence: true
end
