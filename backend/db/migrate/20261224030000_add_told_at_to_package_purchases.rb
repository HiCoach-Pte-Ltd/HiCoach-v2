# When the student who paid for a package was told so by the button they pressed (Packages::Buy). Empty while the answer
# may have been lost: pressing again, through any link for the package, then answers with it and charges nothing.
class AddToldAtToPackagePurchases < ActiveRecord::Migration[8.1]
  def up
    add_column :package_purchases, :told_at, :datetime
    # Those paid before this count as told, or somebody who wants a second one that day would be answered with the first.
    execute "UPDATE package_purchases SET told_at = paid_at WHERE paid_at IS NOT NULL"
  end

  def down = remove_column(:package_purchases, :told_at)
end
