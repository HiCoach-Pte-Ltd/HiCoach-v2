# A coach's promo code on a package purchase (spec, "Promo codes", "A coach's code on a package"; slice 11,
# piece 15). The purchase keeps the code and what it took off the package's price: price_cents stays the
# package's own price, and the student pays price_cents less promo_off_cents. The login's use of the code
# belongs to the purchase, as a lesson's does to the lesson.
class AddPromoCodesToPackagePurchases < ActiveRecord::Migration[8.1]
  def change
    add_reference :package_purchases, :promo_code, type: :uuid, foreign_key: true, index: { where: "promo_code_id IS NOT NULL" }
    add_column :package_purchases, :promo_off_cents, :integer, null: false, default: 0
    # Nothing comes off without a code, and a code never takes off more than the price.
    add_check_constraint :package_purchases, "promo_off_cents >= 0 AND promo_off_cents <= price_cents AND (promo_off_cents = 0 OR promo_code_id IS NOT NULL)",
                         name: "package_purchases_promo_off"

    add_reference :promo_code_uses, :package_purchase, type: :uuid, foreign_key: true,
                                                       index: { unique: true, where: "package_purchase_id IS NOT NULL" }
  end
end
