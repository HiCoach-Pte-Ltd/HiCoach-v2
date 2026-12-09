# The bank account a coach is paid out to (spec, "Payouts and earnings", 9 Dec 2026). The account
# itself is saved with Airwallex as a payout recipient: HiCoach keeps Airwallex's id for it, which
# bank it is and the last 4 digits, never the account number. A coach has one at a time; the ones
# it replaced stay as rows with replaced_at set.
class CreateCoachBankAccounts < ActiveRecord::Migration[8.1]
  def change
    create_table :coach_bank_accounts, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.string :recipient_id, null: false
      t.string :bank, null: false
      t.string :last4, null: false
      t.datetime :replaced_at
      t.timestamps
    end

    add_index :coach_bank_accounts, :coach_profile_id, unique: true, where: "replaced_at IS NULL",
                                                       name: "index_coach_bank_accounts_on_current"
  end
end
