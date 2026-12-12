# A whole account switched off by HiCoach staff (docs/requirements.md, "Accounts that are switched
# off"; Identity::Access is the one rule that reads it).
class AddSwitchedOffToUsers < ActiveRecord::Migration[8.1]
  def change
    # Since when the account is switched off; empty for an open account. The state lives here only.
    add_column :users, :switched_off_at, :datetime

    # Each time staff switched an account off or on again: who, when and why. Never changed. An
    # account the import wrote switched off has no row here.
    create_table :account_switches, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: true
      t.references :staff, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.string :action, null: false
      t.text :note
      t.datetime :created_at, null: false
    end
  end
end
