# One forgotten-password code per user, stored only as a digest (never the code itself).
# A new request replaces the row; a successful reset deletes it.
class CreatePasswordResetCodes < ActiveRecord::Migration[8.1]
  def change
    create_table :password_reset_codes, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.string :code_digest, null: false
      t.datetime :expires_at, null: false
      t.integer :attempts, null: false, default: 0
      t.timestamps
    end
    add_index :password_reset_codes, :expires_at
  end
end
