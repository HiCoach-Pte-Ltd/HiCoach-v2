# The last day credit had before its payer gave it up by closing their account (Student::CloseAccount). expires_on is then
# the day before the closing, so that it counts as run out everywhere.
class AddGivenUpFromToCreditBatches < ActiveRecord::Migration[8.1]
  def change
    add_column :credit_batches, :given_up_from, :date
  end
end
