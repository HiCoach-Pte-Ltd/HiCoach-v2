# Credit a student has, added in one go (spec, "Charging and credits" and "Lesson packages"). It
# belongs to the login that pays, with one coach, for one sport; 60 minutes is one credit.
#
# - source: where it came from. package (bought), weather (a weather cancellation, or the part of a
#   lesson weather stopped), waiver (the coach gave it back), refund (a coach's refund of a lesson),
#   decision (HiCoach decided a disagreement for the student), moved (credit the student had in the old
#   app, brought over by the v1 import: v1 can't tell bought credit from credit given back, so it has
#   no purchase and no lesson; the findings, 9.4), taken_early (money taken before a lesson that was then
#   cancelled; Payments::TakenEarly), coach_cancelled (credit past its last day that a lesson booked in time held when
#   the coach cancelled it; Credits::Settle).
# - lesson: the lesson it was given back for; nil for credit that was bought.
# - expires_on: the last day, in Singapore, it can be booked with. A lesson booked by then keeps
#   its credit even when the lesson is later.
# - given_up_at: when its payer gave it up by closing their account (Student::CloseAccount). Nobody can book with it from
#   then on, and it runs out on its own last day like any other. Nil for all other credit.
#
# What lessons take from it are its uses (CreditUse). Credits::Settle is the one place that
# reserves, returns and adds credit. paid_back_minutes of it were unused when its coach was removed
# and went back to the payer as money (Packages::PayBack): they can't be booked with any more. Unused
# credit taken while the payer's bank has the package's money counts there too, until the dispute is
# won or dropped (Packages::Chargeback), and so does unused credit given back for a lesson whose own payment the bank
# has (Payments::CreditGivenBack). money_back_minutes: of an hour that came back for 4 weeks, how much of paid_back_minutes
# went back as money, for good, whatever the bank does since (Packages::Kept).
class CreditBatch < ApplicationRecord
  SOURCES = %w[package weather waiver refund decision moved taken_early coach_cancelled].freeze

  belongs_to :payer, class_name: "User"
  belongs_to :coach_profile
  belongs_to :sport
  belongs_to :lesson, optional: true
  # The purchase it was bought in, whose money pays the coach as it is used; nil for credit given back, and for
  # credit from before purchases were recorded. Credit for money taken early has one too (PackagePurchase#card_payment).
  belongs_to :package_purchase, optional: true
  # The purchase an hour that came back was first bought in (Packages::Kept). Its money pays the coach nothing more.
  belongs_to :kept_from, class_name: "PackagePurchase", optional: true
  has_many :credit_uses, dependent: :destroy
  # Each time staff extended its expiry (Admin::ExtendCredit).
  has_many :credit_extensions, dependent: :destroy

  validates :source, inclusion: { in: SOURCES }
  validates :minutes, numericality: { only_integer: true, greater_than: 0 }
  validates :added_at, :expires_on, presence: true

  # One payer's credit with one coach for one sport.
  scope :of, ->(payer_id:, coach_profile_id:, sport_id:) { where(payer_id: payer_id, coach_profile_id: coach_profile_id, sport_id: sport_id) }
  # Credit that can still be booked with on that day, the batch that expires soonest first (spec,
  # "Charging and credits", 10).
  scope :bookable, ->(today) { not_run_out(today).where(given_up_at: nil) }
  # The same with credit given up, which has no more use but isn't its coach's money yet.
  scope :not_run_out, ->(today) { where(expires_on: today..).order(:expires_on, :added_at, :id) }

  # Lessons haven't used all of it: some can still be booked with, or is held by a lesson. A coach's old packages
  # are most of what there is, so a screen that needs neither leaves them in the database.
  scope :not_used_up, -> {
    where("credit_batches.minutes > (SELECT COALESCE(SUM(uses.minutes), 0) FROM credit_uses uses " \
          "WHERE uses.credit_batch_id = credit_batches.id AND uses.status = 'used')")
  }

  # Money taken early became credit, or all of that went back as money: whether HiCoach's code on its lesson counts as used.
  after_save -> { PromoCodes::Uses.settle_credit(self) }, if: -> { source == Payments::TakenEarly::SOURCE && (saved_change_to_id? || saved_change_to_paid_back_minutes?) }

  # Bought in a package, with a purchase on record.
  def from_package? = package_purchase_id.present? && source != Payments::TakenEarly::SOURCE

  # Credit the student had in the old app.
  def moved? = source == "moved"

  # The minutes lessons have reserved or used, and those paid back as money.
  def taken_minutes = booked_minutes + paid_back_minutes

  # The minutes lessons hold or have used.
  def booked_minutes = credit_uses.reject(&:returned?).sum(&:minutes)

  # A lesson the coach hasn't accepted yet holds some of it.
  def waiting_for_coach?
    credit_uses.where(status: "reserved").joins(:lesson).exists?(lessons: { status: "waiting_for_coach" })
  end

  # The minutes still free to book with.
  def left_minutes
    [ minutes - taken_minutes, 0 ].max
  end
end
