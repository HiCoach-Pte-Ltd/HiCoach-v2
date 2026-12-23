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

  scope :open, -> { where(status: OPEN) }

  # A failed one that Airwallex never confirmed waits this long before its money can be approved again: an earlier try
  # may have got there without HiCoach hearing it, and Airwallex's list may not show it at once.
  WAITS_AFTER_FAILING = 30.minutes

  # Failed, and HiCoach never heard of a transfer for it.
  def never_confirmed? = status == "failed" && airwallex_id.nil?

  # When its money can be approved again; nil when nothing keeps it.
  def waits_until(now) = (failed_at + WAITS_AFTER_FAILING if never_confirmed? && failed_at && failed_at + WAITS_AFTER_FAILING > now)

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
