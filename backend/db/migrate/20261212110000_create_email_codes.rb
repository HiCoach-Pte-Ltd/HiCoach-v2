# A one-time code emailed to an address for a named purpose (EmailCodes): "password_reset" now, and
# confirming a moved account later (docs/superpowers/plans/2026-12-12-v1-import.md, piece 2).
class CreateEmailCodes < ActiveRecord::Migration[8.1]
  def change
    create_table :email_codes, id: :uuid do |t|
      t.string :purpose, null: false
      t.string :email, null: false
      # HMAC of the code under the app's secret: the code itself is kept nowhere.
      t.string :code_digest, null: false
      t.datetime :expires_at, null: false
      t.integer :wrong_tries, null: false, default: 0

      # One code at a time for an address and a purpose: a new one replaces the one before.
      t.index %i[purpose email], unique: true
      t.index :expires_at
    end
  end
end
