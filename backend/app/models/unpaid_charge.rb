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
#
# Or the package credit a student had used when their bank took the package's payment back (spec,
# "Chargebacks", Joshua, 21 Dec 2026: "if the student already used the credit then they should pay for
# it"; Packages::Chargeback). It is the purchase's, with the reason "package_disputed"; amount_cents is
# what the coach keeps for that credit, so what the student pays is HiCoach's. No card is tried for it:
# staff mark it paid to HiCoach. A purchase has one owing at a time; credit used after one was paid is
# owed as one more.
class UnpaidCharge < ApplicationRecord
  include ForLessonOrClass

  # The ways staff can mark it paid.
  PAID_TO = %w[hicoach coach].freeze
  NOBODY = "nobody".freeze
  CREDIT = "credit".freeze
  PACKAGE_DISPUTED = "package_disputed".freeze
  NO_CARD = "no_card".freeze
  # The lesson was made longer while the student was approving its payment, so part of it was taken (Payments::TakenEarly.pay_part).
  MADE_LONGER = "made_longer".freeze
  # What #why says of a card that was refused, whatever Airwallex's word for it.
  DECLINED = "your card was declined".freeze

  belongs_to :payer, class_name: "User"
  belongs_to :package_purchase, optional: true
  belongs_to :covered_by, class_name: "User", optional: true
  belongs_to :marked_paid_by, class_name: "User", optional: true

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :reason, presence: true
  validate :for_one_thing
  validates :paid_to, inclusion: { in: [ *PAID_TO, NOBODY, CREDIT ] }, allow_nil: true

  after_update_commit { Payments::Unpaid.tell_coach_paid(self) }
  # Credit for weather waits until the lesson is paid (Credits::AfterPayment).
  after_save { Credits::AfterPayment.follow(lesson_id) if saved_change_to_id? || saved_change_to_paid_at? }

  scope :owing, -> { where(paid_at: nil) }
  # What a card can pay, from "Your card": a lesson or a place in a class.
  scope :for_card, -> { where(package_purchase_id: nil) }

  def self.owing_by?(user) = !user.nil? && owing.exists?(payer_id: user.id)

  def paid? = paid_at.present?
  def covered? = covered_at.present?
  def for_package? = package_purchase_id.present?

  # "lesson", "class" or "package", for a sentence.
  def noun = for_package? ? "package" : super

  # The coach it is about.
  def coach_profile = for_package? ? package_purchase.coach_profile : occasion.coach_profile

  # HiCoach's fee on this money: the purchase's own for a package's used credit, else the lesson's or the class's.
  def fee = for_package? ? package_purchase.fee : super

  # Why it isn't paid, for the payer: "your card was declined", say.
  def why
    case reason
    when PACKAGE_DISPUTED then "your bank took back the payment for #{package_purchase&.card_payment_id ? 'it' : 'the package'}"
    when "needs_approval" then "your bank wanted you to approve the payment"
    when NO_CARD then "there was no card to charge"
    when MADE_LONGER then "the lesson was made longer after your payment"
    # Not charged while the account was switched off (SwitchedOff.cover). It doesn't say so: the payer
    # was told by staff, and the card wasn't refused.
    when SwitchedOff::REASON then "it wasn't charged at the time"
    else DECLINED
    end
  end

  private

  def for_one_thing
    return if [ lesson_id, group_class_place_id, package_purchase_id ].compact.one?

    errors.add(:base, "is for one lesson, one place in a class or one package purchase")
  end
end
