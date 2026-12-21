# A person who closed their own account (spec, "A coach who leaves" and "Accounts that are switched
# off"): one more state Identity::Access shuts an account by.
class AddClosedAtToUsers < ActiveRecord::Migration[8.0]
  def change
    add_column :users, :closed_at, :datetime
  end
end
