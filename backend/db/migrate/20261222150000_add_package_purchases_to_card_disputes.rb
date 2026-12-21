# A student disputing a package's payment with their bank (spec, "Chargebacks", Joshua, 21 Dec 2026). A
# dispute is of a lesson's or class place's card payment, or of a package purchase. While the bank has a
# package's money the dispute holds what it took: credit_minutes of the package's unused credit, worth
# credit_cents to the coach, so exactly that goes back if the dispute is won or dropped. The credit the
# student had used is owed as an unpaid charge of the purchase: one owing at a time, and one more for
# credit used after an earlier one was paid.
class AddPackagePurchasesToCardDisputes < ActiveRecord::Migration[8.1]
  def change
    change_column_null :card_disputes, :card_payment_id, true
    add_reference :card_disputes, :package_purchase, type: :uuid, foreign_key: true
    add_column :card_disputes, :credit_minutes, :integer, null: false, default: 0
    add_column :card_disputes, :credit_cents, :integer, null: false, default: 0
    add_check_constraint :card_disputes, "(card_payment_id IS NULL) <> (package_purchase_id IS NULL)", name: "card_disputes_one_payment"

    add_reference :unpaid_charges, :package_purchase, type: :uuid, foreign_key: true,
                                                      index: { unique: true, where: "paid_at IS NULL" }
  end
end
