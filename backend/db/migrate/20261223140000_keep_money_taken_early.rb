# Money Airwallex took where HiCoach asked it only to hold it (Payments::TakenEarly).
#
# - card_payments.taken_early_at: when the money for a lesson still ahead was found taken.
# - package_purchases.card_payment_id: the lesson didn't go ahead, and the payment is now credit. HiCoach holds its money
#   for the coach as it holds a "Paid per lesson" package's, so it is recorded as one, with no package and no hours.
# - left_over_payments: money of a payment that paid for nothing, for staff to settle.
class KeepMoneyTakenEarly < ActiveRecord::Migration[8.1]
  def change
    add_column :card_payments, :taken_early_at, :datetime

    add_reference :package_purchases, :card_payment, type: :uuid, foreign_key: true, index: { unique: true }
    change_column_null :package_purchases, :package_id, true
    change_column_null :package_purchases, :hours, true
    add_check_constraint :package_purchases, "card_payment_id IS NOT NULL OR (package_id IS NOT NULL AND hours IS NOT NULL)",
                         name: "package_purchases_of_a_package_or_a_payment"

    create_table :left_over_payments, id: :uuid do |t|
      t.references :card_payment, type: :uuid, null: false, foreign_key: true, index: { unique: true }
      t.integer :amount_cents, null: false
      t.string :why, null: false
      t.datetime :settled_at
      t.references :settled_by, type: :uuid, foreign_key: { to_table: :users }
      t.timestamps
    end
  end
end
