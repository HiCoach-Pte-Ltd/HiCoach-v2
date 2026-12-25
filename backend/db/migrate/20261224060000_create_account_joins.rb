# An old student's second, empty account, which gives its email and sign-in to the first one (Admin::OldAccounts).
# code_ok_at: when the code sent to the first account's email was typed, signed in to the second.
class CreateAccountJoins < ActiveRecord::Migration[8.1]
  def change
    create_table :account_joins, id: :uuid do |t|
      t.references :first, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.references :second, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.references :started_by, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.references :ended_by, type: :uuid, foreign_key: { to_table: :users }
      t.datetime :code_ok_at
      t.datetime :moved_at
      t.datetime :stopped_at
      t.datetime :created_at, null: false
    end
  end
end
