# When a person nobody has seen for 3 years was emailed that their account closes in 30 days
# (Identity::Inactive; docs/data-retention.md, "Inactive accounts").
class AddInactiveToldAtToUsers < ActiveRecord::Migration[8.0]
  def change
    add_column :users, :inactive_told_at, :datetime
  end
end
