# Money a coach asked to be paid out of their wallet (Coach::Withdraw).
#
# - requested: waiting for its Sunday (paid_on).
# - sending: approved in the admin panel, and a transfer is on its way (its latest Payout).
# - paid: Airwallex paid it; paid_on is then the day it was paid.
# - failed: the transfer didn't go through. The money stays out of the wallet and the withdrawal
#   is sent again (spec, "A payout that fails", 9 Dec 2026).
#
# Staff can hold one back from the list with a reason (held_at, held_by, held_reason).
class Withdrawal < ApplicationRecord
  STATUSES = %w[requested sending paid failed].freeze
  # Those that can be sent: not yet with Airwallex, or back from it.
  TO_SEND = %w[requested failed].freeze
  HELD_REASON_MAX = 500

  belongs_to :coach_profile
  belongs_to :held_by, class_name: "User", optional: true
  has_many :coach_earnings, dependent: :nullify
  has_many :payouts, dependent: :destroy

  scope :to_send, -> { where(status: TO_SEND) }
  scope :unpaid, -> { where.not(status: "paid") }

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :requested_at, :paid_on, presence: true
  validates :status, inclusion: { in: STATUSES }
  # What chargebacks took off it before it was paid (Payments::Chargeback).
  validates :reduced_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :held_reason, length: { maximum: HELD_REASON_MAX }

  def held? = held_at.present?
  def to_send? = TO_SEND.include?(status)
  def latest_payout = payouts.max_by(&:created_at)
end
