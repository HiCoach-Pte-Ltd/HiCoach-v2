# A line for each time money left or came back, for the month's figures (MoneyMove, Admin::MonthFigures). What is gone
# already gets a line on the nearest day its record has: a payout the day it was made, a refund the day it was decided and a
# dispute the day it was opened. The last two aren't the day the money moved, so day_known is false and the page says so.
# What had gone and come back before this has no line: it is 0 in all, and nobody kept the days.
class CreateMoneyMoves < ActiveRecord::Migration[8.1]
  def up
    create_table :money_moves, id: :uuid do |t|
      t.uuid :record_id, null: false
      t.string :kind, null: false
      t.integer :cents, null: false
      t.datetime :moved_at, null: false
      t.boolean :day_known, null: false, default: true
      t.index %i[record_id kind]
      t.index %i[kind moved_at]
    end
    fill
  end

  def down = drop_table(:money_moves)

  TAKEN = "d.status NOT IN ('WON', 'REVERSED') AND (d.stage IN ('CHARGEBACK', 'PRE_ARBITRATION', 'ARBITRATION') OR (d.stage = 'PRE_CHARGEBACK' AND d.status IN ('ACCEPTED', 'LOST')))".freeze

  def fill
    execute <<~SQL
      INSERT INTO money_moves (record_id, kind, cents, moved_at, day_known)
      SELECT id, 'paid_out', amount_cents, created_at, true FROM payouts WHERE airwallex_id IS NOT NULL AND status <> 'failed'
      UNION ALL
      SELECT id, 'refunded', amount_cents, created_at, false FROM card_refunds WHERE status IN ('sent', 'done')
      UNION ALL
      SELECT d.id, 'disputed', d.amount_cents, d.opened_at, false FROM card_disputes d WHERE #{TAKEN}
      UNION ALL
      SELECT d.id, 'disputed_credit', d.credit_cents, d.opened_at, false FROM card_disputes d
      JOIN package_purchases p ON p.id = d.package_purchase_id AND p.payout = 'per_lesson' WHERE d.credit_cents > 0
    SQL
  end
end
