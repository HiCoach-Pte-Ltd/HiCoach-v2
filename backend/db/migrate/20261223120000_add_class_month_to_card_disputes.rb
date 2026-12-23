# A dispute can be of the one payment that took a month of a weekly class (CardDispute).
class AddClassMonthToCardDisputes < ActiveRecord::Migration[8.1]
  def change
    add_reference :card_disputes, :class_month, type: :uuid, foreign_key: true
    remove_check_constraint :card_disputes, "(card_payment_id IS NULL) <> (package_purchase_id IS NULL)", name: "card_disputes_one_payment"
    add_check_constraint :card_disputes, "num_nonnulls(card_payment_id, package_purchase_id, class_month_id) = 1", name: "card_disputes_one_payment"
  end
end
