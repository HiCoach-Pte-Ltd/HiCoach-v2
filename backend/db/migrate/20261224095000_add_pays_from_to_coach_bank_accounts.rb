# The Sunday of the first payout to a bank account that took another one's place (CoachBankAccount.pays_from). Null for a
# first bank account, and for those there already.
class AddPaysFromToCoachBankAccounts < ActiveRecord::Migration[8.1]
  def change = add_column(:coach_bank_accounts, :pays_from, :date)
end
