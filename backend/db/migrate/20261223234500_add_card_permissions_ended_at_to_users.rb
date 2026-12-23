# When Airwallex was last asked, and answered, to end every permission to charge a closed account's cards
# (Payments::LostPermissions.end_all). Nil: not yet.
class AddCardPermissionsEndedAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :card_permissions_ended_at, :datetime
  end
end
