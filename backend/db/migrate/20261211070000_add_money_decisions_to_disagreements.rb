# HiCoach's decisions that move money (spec, "Weather reports, coach no-show and contests", Joshua,
# 11 Dec 2026): what a disagreement gave back, and the refund to the student's card.
class AddMoneyDecisionsToDisagreements < ActiveRecord::Migration[8.1]
  def change
    change_table :disagreements, bulk: true do |t|
      t.integer :refunded_minutes
      t.integer :refunded_cents, null: false, default: 0
      t.integer :refunded_credit_minutes, null: false, default: 0
      t.integer :credit_taken_back_minutes, null: false, default: 0
    end

    create_table :card_refunds, id: :uuid do |t|
      t.references :card_payment, type: :uuid, null: false, foreign_key: true
      t.integer :amount_cents, null: false
      t.string :status, null: false, default: "starting"
      t.string :request_id, null: false
      t.string :airwallex_id
      t.string :airwallex_status
      t.string :failure_reason
      t.timestamps
    end
    add_index :card_refunds, :request_id, unique: true
    add_index :card_refunds, :airwallex_id, unique: true
    add_index :card_refunds, :status
  end
end
