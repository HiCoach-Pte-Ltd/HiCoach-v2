# A package can be priced as a percentage off the coach's hourly rate times its hours (Joshua, 20 Dec
# 2026). Null for a package with a typed price. With a discount, price_cents is worked out from the
# rate, rounded up to the whole dollar, and follows the rate when the coach changes it.
class AddDiscountPercentToPackages < ActiveRecord::Migration[8.1]
  def change
    add_column :packages, :discount_percent, :integer
  end
end
