# A package paid for by PayNow (Packages::PayNow), not by card: money that goes back goes to the bank account
# it came from.
class AddPaynowToPackagePurchases < ActiveRecord::Migration[8.1]
  def change
    add_column :package_purchases, :paynow, :boolean, default: false, null: false
  end
end
