# Paying monthly for a weekly group class (spec, "Monthly subscriptions", Joshua, 11 Dec 2026).
# - group_class_series.monthly_price_cents: what a month costs; null when the class isn't paid monthly.
# - group_class_members.pays_monthly, leaves_on: how they pay, and the last day of a subscription they
#   have stopped.
# - group_class_places.monthly: the month's payment covers it, so it is never held or charged for.
# - class_months: one student's month of a weekly class and the card payment for it.
# - class_month_shares: one class of that month: the student's money for it, and the coach's.
# - card_refunds can belong to a month instead of a card payment.
class CreateClassMonths < ActiveRecord::Migration[8.1]
  OPEN = "status IN ('starting', 'unpaid', 'paid')".freeze

  def change
    add_column :group_class_series, :monthly_price_cents, :integer
    add_column :group_class_members, :pays_monthly, :boolean, null: false, default: false
    add_column :group_class_members, :leaves_on, :date
    add_column :group_class_places, :monthly, :boolean, null: false, default: false

    create_table :class_months, id: :uuid do |t|
      t.references :group_class_series, type: :uuid, null: false, foreign_key: true
      t.references :learner, type: :uuid, null: false, foreign_key: true
      t.references :payer, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.date :month, null: false
      t.boolean :joining, null: false, default: false
      t.integer :value_cents, null: false
      t.integer :amount_cents, null: false
      t.string :status, null: false, default: "starting"
      t.string :intent_id
      t.string :failure_code
      t.datetime :paid_at
      t.timestamps
      t.index :intent_id, unique: true
      t.index %i[group_class_series_id learner_id month], unique: true, where: OPEN, name: "index_class_months_on_one_for_a_learner"
    end

    create_table :class_month_shares, id: :uuid do |t|
      t.references :class_month, type: :uuid, null: false, foreign_key: true
      t.references :group_class, type: :uuid, null: false, foreign_key: true
      t.references :group_class_place, type: :uuid, foreign_key: true
      t.references :taken_off, type: :uuid, foreign_key: { to_table: :class_months }
      t.integer :cents, null: false
      t.integer :coach_cents, null: false
      t.string :status, null: false, default: "kept"
      t.datetime :refunded_at
      t.timestamps
    end

    change_column_null :card_refunds, :card_payment_id, true
    add_reference :card_refunds, :class_month, type: :uuid, foreign_key: true
  end
end
