# The bank account a coach is paid out to (spec, "Payouts and earnings"). The account number is with
# Airwallex only, as a payout recipient: recipient_id is Airwallex's id for it. A row with
# replaced_at set is one the coach replaced that Airwallex hasn't been told to remove yet.
class CoachBankAccount < ApplicationRecord
  # Whole days between the day one account takes another's place and the Sunday of the first payout to it (Q81).
  WAIT_DAYS = 3

  belongs_to :coach_profile

  scope :current, -> { where(replaced_at: nil) }

  validates :recipient_id, presence: true
  validates :bank, inclusion: { in: Payouts::Banks::ALL.map(&:code) }
  validates :last4, format: { with: /\A\d{4}\z/ }

  # The Sunday of the first payout to an account saved now in place of another: this week's when it is saved by Wednesday,
  # the week after from Thursday on.
  def self.pays_from(now)
    from = now.in_time_zone.to_date + WAIT_DAYS + 1
    from + (-from.cwday % 7)
  end

  # Whether it is still too soon to pay this account. Nothing has to be done for that to end: the day comes.
  def waits?(now) = pays_from.present? && now.in_time_zone.to_date < pays_from

  def changed_on = created_at.in_time_zone.to_date

  def bank_name = Payouts::Banks.find(bank).name

  # "DBS / POSB account ending 4321"
  def line = "#{bank_name} account ending #{last4}"
end
