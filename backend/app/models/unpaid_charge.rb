# A lesson that went ahead but whose card payment didn't go through at its end (spec, "A lesson that
# is still unpaid", decided 9 Dec 2026). Every lesson that goes ahead has its money held, so this
# is the last resort for one that still got to its end with no hold and a card that then said no.
#
# - amount_cents: what the payer owes, the part of the lesson credits didn't cover.
# - reason: Airwallex's word for why the card was refused, or "needs_approval" when the bank wanted
#   the student to approve the payment.
# - paid_at: empty while it is owed. Until then the payer can't book (LessonLinks::Confirm), staff
#   see it in the admin panel, and the coach has no earning for the lesson; paying records the
#   earning (Payments::Unpaid).
class UnpaidCharge < ApplicationRecord
  belongs_to :lesson
  belongs_to :payer, class_name: "User"

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :reason, presence: true

  scope :owing, -> { where(paid_at: nil) }

  def self.owing_by?(user) = !user.nil? && owing.exists?(payer_id: user.id)

  def paid? = paid_at.present?

  # "Your bank wanted to approve the payment" or "Your card was declined", for the payer.
  def why = reason == "needs_approval" ? "your bank wanted to approve the payment" : "your card was declined"
end
