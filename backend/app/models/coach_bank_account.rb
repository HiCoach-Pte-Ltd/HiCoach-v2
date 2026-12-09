# The bank account a coach is paid out to (spec, "Payouts and earnings"). The account number is with
# Airwallex only, as a payout recipient: recipient_id is Airwallex's id for it. A row with
# replaced_at set is one the coach replaced that Airwallex hasn't been told to remove yet.
class CoachBankAccount < ApplicationRecord
  belongs_to :coach_profile

  scope :current, -> { where(replaced_at: nil) }

  validates :recipient_id, presence: true
  validates :bank, inclusion: { in: Payouts::Banks::ALL.map(&:code) }
  validates :last4, format: { with: /\A\d{4}\z/ }

  def bank_name = Payouts::Banks.find(bank).name

  # "DBS / POSB account ending 4321"
  def line = "#{bank_name} account ending #{last4}"
end
