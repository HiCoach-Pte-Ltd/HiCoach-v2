# A login moved from v1 whose birth date there is under 18: at the first sign-in a parent takes it over
# (Identity::ParentTakesOver). The birth date itself isn't kept.
class AddParentNeededToUsers < ActiveRecord::Migration[8.0]
  def change
    add_column :users, :parent_needed, :boolean, default: false, null: false
  end
end
