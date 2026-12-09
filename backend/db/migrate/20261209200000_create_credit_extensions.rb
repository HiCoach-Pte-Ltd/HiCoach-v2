# Each time HiCoach's staff extend a batch of credit's expiry (spec, "Charging and credits", decided
# by Joshua on 9 Dec 2026): who, when, from what date to what date, and why.
class CreateCreditExtensions < ActiveRecord::Migration[8.1]
  def change
    create_table :credit_extensions, id: :uuid do |t|
      t.references :credit_batch, type: :uuid, null: false, foreign_key: true
      t.references :staff, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.date :previous_expires_on, null: false
      t.date :expires_on, null: false
      t.text :reason, null: false
      t.timestamps
    end
  end
end
