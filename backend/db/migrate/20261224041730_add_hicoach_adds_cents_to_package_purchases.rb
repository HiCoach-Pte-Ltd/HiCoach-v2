# What HiCoach adds for the coach as the credit of a payment taken early is used, when one of HiCoach's own promo codes
# made that payment smaller (PromoCodes::HicoachPays.for_credit). It is a promo_code earning with the purchase, beside
# the one the lesson itself can have for its own code.
class AddHicoachAddsCentsToPackagePurchases < ActiveRecord::Migration[8.1]
  NAME = "index_coach_earnings_one_promo_code_per_lesson".freeze

  def change
    add_column :package_purchases, :hicoach_adds_cents, :integer, default: 0, null: false
    remove_index :coach_earnings, :lesson_id, unique: true, where: "source = 'promo_code'", name: NAME
    add_index :coach_earnings, :lesson_id, unique: true, where: "source = 'promo_code' AND package_purchase_id IS NULL", name: NAME
  end
end
