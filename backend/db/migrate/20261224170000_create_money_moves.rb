# A line for each time money left or came back, for the month's figures (MoneyMove, Admin::MonthFigures). What is gone
# already gets a line on the nearest day its record has: a payout the day it was made, a refund the day it was decided, and a
# dispute the day the bank took the money, or was opened where that wasn't kept. The day a refund was decided or a dispute
# opened isn't the day the money moved, so day_known is false and the page says so.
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
      t.index :record_id, unique: true, where: "kind = 'taken'", name: "index_money_moves_on_taken_once"
    end
    fill
  end

  def down = drop_table(:money_moves)

  TAKEN = "d.status NOT IN ('WON', 'REVERSED') AND (d.stage IN ('CHARGEBACK', 'PRE_ARBITRATION', 'ARBITRATION') OR (d.stage = 'PRE_CHARGEBACK' AND d.status IN ('ACCEPTED', 'LOST')))".freeze

  # What the student's bank had of left-over money.
  BANK_HAD = "LEAST(l.amount_cents, (SELECT COALESCE(SUM(d.amount_cents), 0) FROM card_disputes d WHERE d.card_payment_id = l.card_payment_id AND #{TAKEN}))".freeze

  def fill
    execute <<~SQL
      INSERT INTO money_moves (record_id, kind, cents, moved_at, day_known)
      SELECT id, 'paid_out', amount_cents, created_at, true FROM payouts WHERE airwallex_id IS NOT NULL AND status <> 'failed'
      UNION ALL
      SELECT id, 'refunded', amount_cents, created_at, false FROM card_refunds WHERE status IN ('sent', 'done')
      UNION ALL
      SELECT p.id, 'taken', COALESCE(CASE WHEN p.status IN ('charged', 'credited') OR p.taken_early_at IS NOT NULL THEN p.charged_cents END, l.amount_cents, p.amount_cents),
             COALESCE(p.taken_early_at, l.taken_at, CASE WHEN p.status IN ('charged', 'credited') THEN p.settled_at END, l.created_at, p.created_at), true
      FROM card_payments p LEFT JOIN left_over_payments l ON l.card_payment_id = p.id
      WHERE p.status IN ('charged', 'credited') OR p.taken_early_at IS NOT NULL OR l.id IS NOT NULL
      UNION ALL
      SELECT id, 'by_hand', COALESCE(hicoach_paid_cents, amount_cents), settled_at, true FROM card_refunds
      WHERE settled_at IS NOT NULL AND COALESCE(hicoach_paid_cents, amount_cents) > 0
      UNION ALL
      SELECT id, 'covered', amount_cents - hicoach_paid_cents, settled_at, true FROM card_refunds WHERE settled_at IS NOT NULL AND hicoach_paid_cents < amount_cents
      UNION ALL
      SELECT l.id, 'by_hand', l.amount_cents - #{BANK_HAD}, l.settled_at, true FROM left_over_payments l WHERE l.settled_at IS NOT NULL AND l.amount_cents > #{BANK_HAD}
      UNION ALL
      SELECT l.id, 'covered', #{BANK_HAD}, l.settled_at, true FROM left_over_payments l WHERE l.settled_at IS NOT NULL AND #{BANK_HAD} > 0
      UNION ALL
      SELECT id, 'by_hand', by_hand_cents, by_hand_at, true FROM left_over_payments WHERE settled_at IS NULL AND by_hand_cents > 0
      UNION ALL
      SELECT id, 'recorded', refunded_cents, COALESCE(refund_recorded_at, opened_at), true FROM card_disputes WHERE refunded_cents > 0
      UNION ALL
      SELECT d.id, 'disputed', d.amount_cents, COALESCE(d.taken_at, d.opened_at), d.taken_at IS NOT NULL FROM card_disputes d WHERE #{TAKEN}
      UNION ALL
      SELECT d.id, 'disputed_credit', d.credit_cents, COALESCE(d.taken_at, d.opened_at), d.taken_at IS NOT NULL FROM card_disputes d
      JOIN package_purchases p ON p.id = d.package_purchase_id AND p.payout = 'per_lesson' WHERE d.credit_cents > 0
    SQL
  end
end
