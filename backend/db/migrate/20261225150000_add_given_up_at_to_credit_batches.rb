# When its payer gave the credit up by closing their account (Student::CloseAccount). It can't be booked with from then on,
# and runs out on its own last day.
class AddGivenUpAtToCreditBatches < ActiveRecord::Migration[8.1]
  def change
    add_column :credit_batches, :given_up_at, :datetime
  end
end
