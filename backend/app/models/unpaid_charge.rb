# A lesson that went ahead but whose card payment didn't go through at its end (spec, "A lesson that
# is still unpaid", decided 9 Dec 2026). Every lesson that goes ahead has its money held, so this
# is the last resort for one that still got to its end with no hold and a card that then said no.
# A student's place in a group class is owed for in the same way.
#
# - amount_cents: what the payer owes, the part of the lesson credits didn't cover.
# - reason: Airwallex's word for why the card was refused, "needs_approval" when the bank wanted
#   the student to approve the payment, or "account_switched_off" when staff had HiCoach pay the coach
#   while the payer's account was switched off and the card was never tried (SwitchedOff.cover).
# - paid_at: empty while it is owed. Until then the payer can't book (LessonLinks::Confirm), staff
#   see it in the admin panel, and the coach has no earning for the lesson; paying records the
#   earning (Payments::Unpaid).
# - covered_at, covered_by: a staff member had HiCoach pay the coach while the payer still owes
#   (decided 9 Dec 2026). The coach's earning is recorded then, and not again when the payer pays.
# - paid_to, marked_paid_by: paid outside the app, as a staff member marked it: "hicoach" (for
#   example by PayNow; the coach earns as usual) or "coach" (cash to the coach; no earning). "nobody":
#   HiCoach decided a disagreement for the student, so it isn't owed any more
#   (Disagreements::GiveBack). "credit": a renewed package's new credit paid it (Packages::PayOwed);
#   amount_cents is then what the card would have paid. Empty when it was paid by card.
class UnpaidCharge < ApplicationRecord
  include ForLessonOrClass

  # The ways staff can mark it paid.
  PAID_TO = %w[hicoach coach].freeze
  NOBODY = "nobody".freeze
  CREDIT = "credit".freeze

  belongs_to :payer, class_name: "User"
  belongs_to :covered_by, class_name: "User", optional: true
  belongs_to :marked_paid_by, class_name: "User", optional: true

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :reason, presence: true
  validate :for_one_thing
  validates :paid_to, inclusion: { in: [ *PAID_TO, NOBODY, CREDIT ] }, allow_nil: true

  scope :owing, -> { where(paid_at: nil) }

  def self.owing_by?(user) = !user.nil? && owing.exists?(payer_id: user.id)

  def paid? = paid_at.present?
  def covered? = covered_at.present?

  # Why it isn't paid, for the payer: "your card was declined", say.
  def why
    case reason
    when "needs_approval" then "your bank wanted to approve the payment"
    # Not charged while the account was switched off (SwitchedOff.cover). It doesn't say so: the payer
    # was told by staff, and the card wasn't refused.
    when SwitchedOff::REASON then "it wasn't charged at the time"
    else "your card was declined"
    end
  end
end
