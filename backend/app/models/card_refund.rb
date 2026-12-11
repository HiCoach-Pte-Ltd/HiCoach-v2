# Money going back to the card a lesson was paid with, because HiCoach decided a disagreement for
# the student (Disagreements::GiveBack). Payments::SendRefund asks Airwallex for it.
#
# - starting: decided; Airwallex hasn't been heard to accept it yet.
# - sent: Airwallex has it (airwallex_status is its own word, RECEIVED).
# - done: the card's side accepted it. The student's bank can take some days to show it.
# - failed: it didn't go through; failure_reason is Airwallex's reason. Staff send it again from the
#   Disagreements page, with a new request_id.
class CardRefund < ApplicationRecord
  STATUSES = %w[starting sent done failed].freeze

  belongs_to :card_payment
  has_one :lesson, through: :card_payment

  validates :status, inclusion: { in: STATUSES }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :request_id, presence: true, uniqueness: true

  before_validation { self.request_id ||= SecureRandom.uuid }

  # Those Airwallex is still to be asked about.
  scope :under_way, -> { where(status: %w[starting sent]) }
  scope :failed, -> { where(status: "failed") }

  def failed? = status == "failed"

  # Where it stands, in the words staff read.
  def standing
    case status
    when "starting" then "not with Airwallex yet"
    when "sent" then "being sent by Airwallex"
    when "done" then "sent to the card"
    else "didn't go through: #{failure_reason}"
    end
  end
end
