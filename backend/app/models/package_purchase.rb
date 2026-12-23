# One student's payment for a package (spec, "Lesson packages" and "Package money"). It keeps the
# package as it was when they paid: a later change to the package never reaches it.
#
# - starting: Airwallex's form is open in the student's browser, or was left.
# - paid: the money was taken and the credit given (its CreditBatch). On a site where payments are
#   off, or when a promo code took the whole price, nothing is taken (charged_cents 0) and the coach
#   receives nothing for it. paynow says it was paid by PayNow and not by card (Packages::PayNow).
# - failed: the payment didn't go through, or a newer try replaced it.
#
# A coach's promo code (spec, "Promo codes", "A coach's code on a package"): price_cents stays the package's
# own price, which a renewal is compared with, and promo_off_cents is what the code took off it. The coach
# bears it: the fee and the coach's money below are worked out on what was charged.
#
# The coach's money: what was charged less HiCoach's package fee, taken once, at the fee in force when the
# purchase was made (HasFee). A renewal is a purchase of its own, with the fee of its own day. So is a new
# try at the same link after the bank asked to approve the first.
# "Paid upfront" puts all of it in the wallet when the student pays. "Paid per lesson" puts it in as
# the credit is used (Packages::Earn):
# paid_out_cents is what has reached the wallet, for earned_minutes of the credit, expired_minutes
# of them expired unused; settled_at is when the last of it did.
#
# A coach who is removed pays back what the unused credit is worth (Packages::PayBack):
# paid_back_cents went back to the card it was bought with (its CardRefunds), for the batch's
# paid_back_minutes. Unused credit taken while the student's bank has the package's money counts in
# both in the same way, and its dispute keeps how much, so it can go back (Packages::Chargeback).
class PackagePurchase < ApplicationRecord
  STATUSES = %w[starting paid failed].freeze

  include HasFee

  belongs_to :package
  belongs_to :package_link, optional: true
  belongs_to :coach_profile
  belongs_to :sport
  belongs_to :payer, class_name: "User"
  has_one :credit_batch, dependent: :nullify
  has_many :coach_earnings, dependent: :nullify
  has_many :card_refunds, dependent: :restrict_with_exception
  # The student disputing its payment with their bank, and what they then owe for the credit they
  # had used (Packages::Chargeback).
  has_many :card_disputes, dependent: :restrict_with_exception
  has_many :unpaid_charges, dependent: :restrict_with_exception
  # Auto-renew (Packages::Renew): the purchase this one renewed, and the latest try at renewing it.
  belongs_to :renewed_from, class_name: "PackagePurchase", optional: true
  has_one :renewal, -> { order(created_at: :desc) }, class_name: "PackagePurchase", foreign_key: :renewed_from_id,
                                                    inverse_of: :renewed_from, dependent: :nullify

  # The coach's promo code the student typed, and the login's use of it (PromoCodes::Uses).
  belongs_to :promo_code, optional: true
  has_one :promo_code_use, dependent: :destroy

  validates :status, inclusion: { in: STATUSES }
  validates :payout, inclusion: { in: Package::PAYOUTS }
  validates :hours, :price_cents, :expiry_weeks, numericality: { only_integer: true, greater_than: 0 }

  scope :paid, -> { where(status: "paid") }
  # The package links somebody has bought through. A renewal has no link, and one empty id in a "not in"
  # list would match nothing.
  def self.linked = paid.where.not(package_link_id: nil).select(:package_link_id)

  # A payment that failed or was given up gives the use of its promo code back.
  after_save -> { PromoCodes::Uses.settle_purchase(self) }, if: :saved_change_to_status?

  # What Airwallex took for it, also for a try that failed after its money was taken.
  def taken_cents = paid? ? charged_cents : due_cents
  def paid? = status == "paid"
  def upfront? = payout == "upfront"
  def minutes = hours * 60

  # What the student pays for it: the package's price as it was, less what the promo code took off. The
  # one amount asked of the card; charged_cents is this once it is taken.
  def due_cents = price_cents - promo_off_cents

  # Whether what the student pays covers HiCoach's fee on it, at this purchase's own fee: nothing at all (a
  # promo code took the whole price, so there is no fee), or at least the lowest price a package of its
  # hours could have on the day it was made. Packages::Quote allows no other purchase, and Packages::Buy.take
  # takes no other.
  def covers_its_fee? = due_cents.zero? || due_cents >= fee.package_minimum_cents(hours)

  # What the coach receives for it in all.
  def coach_cents = fee.package_coach_receives_cents(charged_cents, hours)

  # One hour of its credit, to the coach: rounded down to the cent (spec, "Rounding a credit's value").
  def hour_cents = coach_cents / hours

  def settled? = !settled_at.nil?
end
