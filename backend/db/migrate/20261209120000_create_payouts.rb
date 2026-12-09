# The Sunday payouts (spec, "Payouts and earnings", 9 Dec 2026). A payout is one transfer HiCoach
# asked Airwallex to send for a withdrawal: who approved it, the bank account it went to (as HiCoach
# keeps one: Airwallex's id, the bank, the last 4 digits) and what Airwallex says came of it. A
# withdrawal whose payout failed gets another payout when it is sent again. request_id is sent to
# Airwallex with the transfer, so one payout can never become two transfers.
#
# Staff can hold a withdrawal back from the list, with a reason.
class CreatePayouts < ActiveRecord::Migration[8.1]
  def change
    create_table :payouts, id: :uuid do |t|
      t.references :withdrawal, type: :uuid, null: false, foreign_key: true
      t.references :staff, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.integer :amount_cents, null: false
      t.string :recipient_id, null: false
      t.string :bank, null: false
      t.string :last4, null: false
      t.string :request_id, null: false, index: { unique: true }
      t.string :airwallex_id, index: { unique: true }
      t.string :status, null: false, default: "starting"
      t.string :airwallex_status
      t.string :failure_reason
      t.datetime :paid_at
      t.datetime :failed_at
      t.timestamps
    end

    add_column :withdrawals, :held_at, :datetime
    add_column :withdrawals, :held_reason, :string
    add_reference :withdrawals, :held_by, type: :uuid, foreign_key: { to_table: :users }
  end
end
