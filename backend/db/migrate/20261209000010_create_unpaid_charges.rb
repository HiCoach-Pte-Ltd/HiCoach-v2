# A lesson that went ahead but whose card payment didn't go through at its end (spec, "A lesson that
# is still unpaid", decided 9 Dec 2026). The rule that no lesson goes ahead without its money held
# makes this rare; this is the record for when it happens anyway. One row for a lesson: what is
# owed and by whom, and when it was paid. While paid_at is empty the payer can't book.
class CreateUnpaidCharges < ActiveRecord::Migration[8.1]
  def change
    create_table :unpaid_charges, id: :uuid do |t|
      t.references :lesson, type: :uuid, null: false, foreign_key: true, index: { unique: true }
      t.references :payer, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.integer :amount_cents, null: false
      t.string :reason, null: false
      t.datetime :paid_at
      t.timestamps
    end
  end
end
