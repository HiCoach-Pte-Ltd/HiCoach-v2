# Money a coach asked to be paid out of their wallet (Coach::Withdraw).
#
# - requested: waiting for its Sunday (paid_on).
# - sending: approved in the admin panel, and a transfer is on its way (its latest Payout).
# - paid: Airwallex paid it; paid_on is then the day it was paid.
# - failed: the transfer didn't go through. The money stays out of the wallet and the withdrawal
#   is sent again (spec, "A payout that fails", 9 Dec 2026).
# - used_up: it was sent and failed, and payments that went back then took all of it
#   (Payments::Chargeback.recover). It counts for nothing and is never sent; it is kept for staff,
#   with its payouts, and reduced_cents is what was taken.
#
# It can have been sent twice: one payout was called failed, another was sent, and both arrived (Payouts::Outcome).
# extra_cents is what arrived besides amount_cents. It is off the wallet too, since extra_at (M212), and staff say when they
# have dealt with it (extra_dealt_at, extra_dealt_by).
#
# Staff can hold one back from the list with a reason (held_at, held_by, held_reason).
class Withdrawal < ApplicationRecord
  STATUSES = %w[requested sending paid failed used_up].freeze
  # Those that can be sent: not yet with Airwallex, or back from it.
  TO_SEND = %w[requested failed].freeze
  HELD_REASON_MAX = 500

  belongs_to :coach_profile
  belongs_to :held_by, class_name: "User", optional: true
  belongs_to :extra_dealt_by, class_name: "User", optional: true
  has_many :coach_earnings, dependent: :nullify
  has_many :payouts, dependent: :destroy

  scope :to_send, -> { where(status: TO_SEND) }
  scope :unpaid, -> { where.not(status: %w[paid used_up]) }

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }, unless: :used_up?
  validates :amount_cents, numericality: { equal_to: 0 }, if: :used_up?
  validates :requested_at, :paid_on, presence: true
  validates :status, inclusion: { in: STATUSES }
  # What chargebacks took off it before it was paid (Payments::Chargeback).
  validates :reduced_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :extra_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :held_reason, length: { maximum: HELD_REASON_MAX }

  # Why reduced_cents came off, in words: what came off the wallet since the coach asked for this.
  def reduced_for
    since = requested_at..updated_at
    Coach::Wallet.taken_for(coach_profile.coach_earnings.where(earned_at: since), twice: coach_profile.withdrawals.where.not(id: id).exists?(extra_at: since))
  end

  # The Sunday it is to be paid to this bank account: later than the coach asked for it, for one that was just changed.
  def pay_on(account) = [ paid_on, account&.pays_from ].compact.max

  def used_up? = status == "used_up"
  def held? = held_at.present?
  def to_send? = TO_SEND.include?(status)
  def latest_payout = payouts.max_by(&:created_at)
end
