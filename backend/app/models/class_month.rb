# One student's month of a weekly group class, paid for in one payment (spec, "Monthly
# subscriptions", Joshua, 11 Dec 2026). GroupClasses::PayMonth takes the money.
#
# - starting: the card hasn't said yes yet. For a student who is joining, that can be because their
#   bank wants to approve it with them.
# - unpaid: the payment on the 1st didn't go through. The student is told, and keeps their place until
#   pay_by.
# - paid: the money was taken.
# - failed: nothing was taken, and nobody waits for it any more.
#
# month: its first day. joining: the payment a student joins with, or changes to paying monthly with;
# otherwise the one on the 1st. value_cents: the price for the classes it covers (shares).
# amount_cents: what the card is charged, which is less when classes cancelled before come off it
# (taken_off).
class ClassMonth < ApplicationRecord
  STATUSES = %w[starting unpaid paid failed].freeze
  KEPT_UNTIL_BEFORE = 24.hours

  belongs_to :group_class_series
  belongs_to :learner
  belongs_to :payer, class_name: "User"
  has_many :shares, class_name: "ClassMonthShare", dependent: :destroy
  has_many :taken_off, class_name: "ClassMonthShare", foreign_key: :taken_off_id, inverse_of: :taken_off, dependent: :nullify
  has_many :card_refunds, dependent: :destroy
  has_many :card_disputes, dependent: :destroy

  validates :status, inclusion: { in: STATUSES }
  validates :month, presence: true
  validates :value_cents, :amount_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  scope :open, -> { where(status: %w[starting unpaid]) }
  scope :paid, -> { where(status: "paid") }

  delegate :coach_profile, to: :group_class_series

  def paid? = status == "paid"
  # What the card was charged, as a CardPayment's or a PackagePurchase's.
  def charged_cents = amount_cents
  alias_method :taken_cents, :charged_cents

  # What becomes of money of it that is the student's again (a class the coach cancelled), to follow "S$36 of the month
  # you paid", for its payer. It isn't sent while their bank has the payment (Payments::Chargeback.why_no_refund).
  # shortcut: a refund isn't tied to its class, so this is said of each class of the month that went back; tie them if months return.
  def back_words
    failed, others = card_refunds.partition(&:failed?)
    waiting = failed.reject(&:settled_by_hand?)
    return CardRefund.not_sent(failed) if failed.any? && waiting.empty?

    # What went back before says nothing of a class cancelled since, whose refund is still to be made.
    to_make = ClassMonthShare.waiting_back.exists?(class_month: self)
    unless waiting.empty? && !to_make && others.any? { _1.status.in?(%w[sent done]) }
      return "can't go back to your card while your bank looks at your dispute" unless card_disputes.all?(&:over?)

      bank = card_disputes.select(&:money_taken?).sum(&:amount_cents)
      return "isn't sent to your card, because your bank gave you #{Copy.money(bank)} of that payment back" if bank.positive?
    end
    CardRefund.not_sent(waiting, to: "your card") || "goes back to your card"
  end

  # "S$36 goes back to your card" until the card's side has accepted it, then "went back". Said of the month, like back_words.
  def refund_verb = card_refunds.any?(&:under_way?) ? "goes" : "went"

  def open? = status.in?(%w[starting unpaid])

  # "December".
  def name = month.strftime("%B")

  # The first class it covers that the coach hasn't cancelled.
  def first_class = shares.map(&:group_class).select { _1.status == "open" }.min_by(&:starts_at)

  # Until when an unpaid month keeps the place: 24 hours before its first class, or the start of a
  # class that was nearer than that on the day of the payment. nil when the coach cancelled every class of it.
  def pay_by
    first = first_class or return
    usual = first.starts_at - KEPT_UNTIL_BEFORE
    usual > created_at ? usual : first.starts_at
  end
end
