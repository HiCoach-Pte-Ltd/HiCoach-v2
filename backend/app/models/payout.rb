# One transfer HiCoach asked Airwallex to send for a withdrawal (spec, "Payouts and earnings",
# 9 Dec 2026).
#
# - starting: approved; Airwallex hasn't been heard to accept it yet.
# - sent: Airwallex has it and is sending it (airwallex_status is Airwallex's own word, such as
#   SCHEDULED, PROCESSING or SENT).
# - paid: Airwallex's bank has paid it. It can still fail after this, if the coach's bank turns it
#   away, and then becomes failed.
# - failed: it didn't go through; failure_reason is Airwallex's reason. The withdrawal waits to be
#   sent again, as another payout.
class Payout < ApplicationRecord
  STATUSES = %w[starting sent paid failed].freeze
  OPEN = %w[starting sent].freeze

  belongs_to :withdrawal
  belongs_to :staff, class_name: "User"

  # Each time the money left Airwallex or came back, for the month's figures. Airwallex has it when it has an id of its own.
  after_save { MoneyMove.keep(self) }

  scope :open, -> { where(status: OPEN) }

  def failed? = status == "failed"

  def keep_money_lines(**) = MoneyMove.follow(self, "paid_out", airwallex_id && !failed? ? amount_cents : 0)

  # Failed, and HiCoach never heard of a transfer for it.
  def never_confirmed? = failed? && airwallex_id.nil?

  # When its money can be approved again; nil when nothing keeps it. One never confirmed waits: an earlier try may have
  # got there without HiCoach hearing it.
  def waits_until(now) = (failed_at + Payments::SHOWS_WITHIN if never_confirmed? && failed_at && failed_at + Payments::SHOWS_WITHIN > now)

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :recipient_id, :request_id, presence: true
  validates :bank, inclusion: { in: Payouts::Banks::ALL.map(&:code) }
  validates :last4, format: { with: /\A\d{4}\z/ }
  validates :status, inclusion: { in: STATUSES }

  # "DBS / POSB account ending 4321"
  def bank_line = "#{Payouts::Banks.find(bank).name} account ending #{last4}"

  # Where it stands, in the words staff read.
  def standing
    case status
    when "starting" then "Not with Airwallex yet"
    when "sent" then airwallex_status == "IN_APPROVAL" ? "Waiting for approval in Airwallex" : "Being sent"
    when "paid" then "Paid"
    else "Failed"
    end
  end
end
