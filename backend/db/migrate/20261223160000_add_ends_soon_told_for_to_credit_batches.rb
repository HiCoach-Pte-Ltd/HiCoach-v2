# The last day the payer was told this credit is about to end on (Credits::EndsSoon). Empty: not told yet.
class AddEndsSoonToldForToCreditBatches < ActiveRecord::Migration[8.1]
  def change
    add_column :credit_batches, :ends_soon_told_for, :date
  end
end
