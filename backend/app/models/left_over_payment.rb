# Money Airwallex took from a student's card that paid for nothing, or not all of it, for staff to settle by hand (the
# admin panel's Unpaid page): what is done with it isn't decided (docs/decisions-to-check.md, M126 and M141).
#
# - The distance charge in money taken before a lesson (Payments::TakenEarly) when no trip was made and none is due.
# - What such money was more than the lesson, made shorter while the student was paying, costs.
# - A payment that was only to be held, for a place in a group class; or one for something paid meanwhile (Payments::Sync).
#   The first goes back to the card once the place has nothing to pay (card_refund; Payments::PlaceMoneyBack).
#
# why: the reason, as staff read it. settled_at says staff have dealt with it, which moves no money.
class LeftOverPayment < ApplicationRecord
  DISTANCE = "the distance charge: no trip was made, so nobody has earned it".freeze
  CHANGED = "the lesson costs less than was taken: it was changed while the student was paying".freeze
  ONLY_HELD = "nothing was owed for it: the money was only to be held".freeze

  belongs_to :card_payment
  belongs_to :card_refund, optional: true
  belongs_to :settled_by, class_name: "User", optional: true

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :why, presence: true

  # Those staff are to settle.
  scope :open, -> { where(settled_at: nil, card_refund_id: nil) }

  # Safe to call again: a payment has one, and the first stands. Call it with the payment locked.
  def self.record(payment, cents, why)
    find_or_create_by!(card_payment: payment) { _1.assign_attributes(amount_cents: cents, why: why) } if cents.positive?
  end

  # Why cents of money taken before the lesson are left over.
  def self.why(lesson, cents) = lesson.status != "completed" && cents <= lesson.surcharge_cents ? DISTANCE : CHANGED

  def settled? = settled_at.present?
end
