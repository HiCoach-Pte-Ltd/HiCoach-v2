# Money Airwallex took from a student's card that paid for nothing, or not all of it, for staff to settle by hand (the
# admin panel's Unpaid page): what is done with it isn't decided (docs/decisions-to-check.md, M126 and M127).
#
# - The distance charge in money taken before a lesson (Payments::TakenEarly) when no trip was made and none is due.
# - A payment that was only to be held, for a place in a group class; or one for something paid meanwhile (Payments::Sync).
#
# why: the reason, as staff read it. Nothing here moves money: settled_at says staff have dealt with it.
class LeftOverPayment < ApplicationRecord
  DISTANCE = "the distance charge: no trip was made, so nobody has earned it".freeze

  belongs_to :card_payment
  belongs_to :settled_by, class_name: "User", optional: true

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :why, presence: true

  scope :open, -> { where(settled_at: nil) }

  # Safe to call again: a payment has one, and the first stands. Call it with the payment locked.
  def self.record(payment, cents, why)
    find_or_create_by!(card_payment: payment) { _1.assign_attributes(amount_cents: cents, why: why) } if cents.positive?
  end

  def settled? = settled_at.present?
end
