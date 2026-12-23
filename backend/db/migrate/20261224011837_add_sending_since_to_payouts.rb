# When a try to send the payout began, while it is on its way (Payouts::Send): one try at a time.
class AddSendingSinceToPayouts < ActiveRecord::Migration[8.1]
  def change
    add_column :payouts, :sending_since, :datetime
  end
end
