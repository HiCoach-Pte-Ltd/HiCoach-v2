# Money going back to the card a lesson was paid with, because HiCoach decided a disagreement for
# the student (Disagreements::GiveBack), or to the card a month of a weekly class was paid with,
# because the coach cancelled a class of it and no later month is left to take it off
# (GroupClasses::Subscriptions), or to the card a package was paid with, because its coach was
# removed with some of its credit unused (Packages::PayBack). Payments::SendRefund asks Airwallex for it.
#
# - starting: decided; Airwallex hasn't been heard to accept it yet.
# - sent: Airwallex has it (airwallex_status is its own word, RECEIVED).
# - done: the card's side accepted it. The student's bank can take some days to show it.
# - failed: it didn't go through; failure_reason is Airwallex's reason. Staff send it again from the
#   Disagreements page, or from the removed coach's page, with a new request_id once Airwallex has had it.
class CardRefund < ApplicationRecord
  STATUSES = %w[starting sent done failed].freeze

  belongs_to :card_payment, optional: true
  belongs_to :class_month, optional: true
  belongs_to :package_purchase, optional: true
  has_one :lesson, through: :card_payment

  validates :status, inclusion: { in: STATUSES }
  validate { errors.add(:base, "is for one payment") unless [ card_payment_id, class_month_id, package_purchase_id ].one?(&:present?) }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :request_id, presence: true, uniqueness: true

  before_validation { self.request_id ||= SecureRandom.uuid }

  # Those Airwallex is still to be asked about.
  scope :under_way, -> { where(status: %w[starting sent]) }
  scope :failed, -> { where(status: "failed") }

  def failed? = status == "failed"
  def done? = status == "done"
  def under_way? = !failed? && !done?

  # The payment at Airwallex the money goes back from.
  def intent_id = (card_payment || class_month || package_purchase).intent_id

  # Staff read "given back" only once it is: "standing" says how far it has come.
  def label = done? ? "Given back to the card" : "To go back to the card"

  # Where it stands, in the words staff read.
  def standing
    case status
    when "starting" then "not with Airwallex yet"
    when "sent" then "being sent by Airwallex"
    when "done" then "sent to the #{package_purchase&.paynow? ? "bank account it was paid from" : "card"}"
    else "didn't go through: #{failure_reason}"
    end
  end
end
