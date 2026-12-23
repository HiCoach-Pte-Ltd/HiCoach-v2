# When the student who paid for a package was told so by the button they pressed (Packages::Buy). Empty while the answer
# may have been lost: pressing again, through any link for the package, then answers with it and charges nothing.
class AddToldAtToPackagePurchases < ActiveRecord::Migration[8.1]
  def change
    add_column :package_purchases, :told_at, :datetime
  end
end
