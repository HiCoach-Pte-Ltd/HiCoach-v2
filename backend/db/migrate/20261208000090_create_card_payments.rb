# A hold on a student's saved card for one lesson, and later the charge made from it (spec,
# "Charging and credits"). Airwallex calls it a payment intent: authorised (held) first, captured
# (charged) at the lesson's end or cancelled (released). A lesson has at most one that is still
# open; a failed or released one stays as a record.
class CreateCardPayments < ActiveRecord::Migration[8.1]
  def change
    create_table :card_payments, id: :uuid do |t|
      t.references :lesson, type: :uuid, null: false, foreign_key: true
      t.references :payer, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.references :payment_card, type: :uuid, null: false, foreign_key: true
      t.string :intent_id
      t.integer :amount_cents, null: false
      t.integer :charged_cents
      t.string :status, null: false, default: "starting"
      t.string :failure_code
      t.datetime :held_at
      t.datetime :settled_at
      t.timestamps
    end
    add_index :card_payments, :intent_id, unique: true
    add_index :card_payments, :lesson_id, unique: true, where: "status IN ('starting', 'held', 'needs_action')",
                                          name: "index_card_payments_on_open_lesson"
  end
end
