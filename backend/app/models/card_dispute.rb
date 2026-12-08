# A student's dispute of a card charge with their bank, as Airwallex reports it (spec,
# "Chargebacks"). One row for each dispute at Airwallex; Payments::Chargeback keeps it up to date
# and makes the coach's wallet match it.
#
# - stage: how far the bank has taken it. RFI (the bank only asks for information), PRE_CHARGEBACK,
#   CHARGEBACK (the bank has taken the money back), PRE_ARBITRATION, ARBITRATION.
# - status: REQUIRES_RESPONSE, CHALLENGED (HiCoach has answered), ACCEPTED, PENDING_CLOSURE,
#   PENDING_DECISION, EXPIRED, WON, LOST, REVERSED (the bank dropped it).
# - amount_cents: what is disputed, never more than was charged.
# - respond_by: when Airwallex needs HiCoach's answer.
class CardDispute < ApplicationRecord
  # From these stages on the bank has the money, until the dispute is won or dropped.
  TAKEN_STAGES = %w[CHARGEBACK PRE_ARBITRATION ARBITRATION].freeze
  RETURNED_STATUSES = %w[WON REVERSED].freeze
  # Given up before the bank took the money: it is refunded.
  CONCEDED_STATUSES = %w[ACCEPTED LOST].freeze
  OVER_STATUSES = (RETURNED_STATUSES + CONCEDED_STATUSES + %w[EXPIRED]).freeze

  belongs_to :card_payment
  has_one :lesson, through: :card_payment
  has_many :coach_earnings, dependent: :nullify

  validates :airwallex_id, :stage, :status, :opened_at, presence: true
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }

  scope :needing_answer, -> { where(status: "REQUIRES_RESPONSE") }

  # Whether the student's bank has the money now, so it is off the coach's wallet.
  def money_taken?
    return false if RETURNED_STATUSES.include?(status)

    TAKEN_STAGES.include?(stage) || (stage == "PRE_CHARGEBACK" && CONCEDED_STATUSES.include?(status))
  end

  def over? = OVER_STATUSES.include?(status)

  # Where it stands, in words, for HiCoach's staff.
  def standing
    case status
    when "REQUIRES_RESPONSE" then stage == "RFI" ? "The bank is asking for information" : "Needs HiCoach's answer"
    when "CHALLENGED" then "Answered, waiting for the bank"
    when "PENDING_CLOSURE" then "Airwallex is reviewing it"
    when "PENDING_DECISION" then "The card network is deciding"
    when "ACCEPTED" then "Accepted: the student keeps the money"
    when "LOST" then "Lost: the student keeps the money"
    when "WON" then "Won: the money is back"
    when "REVERSED" then "Dropped by the bank"
    when "EXPIRED" then "Not answered in time"
    else status.to_s.humanize
    end
  end
end
