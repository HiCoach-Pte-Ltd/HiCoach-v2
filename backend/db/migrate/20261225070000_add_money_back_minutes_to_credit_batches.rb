# How much of an hour that came back for 4 weeks went back to the payer as money (Packages::Kept, M246).
class AddMoneyBackMinutesToCreditBatches < ActiveRecord::Migration[8.1]
  def change
    add_column :credit_batches, :money_back_minutes, :integer, null: false, default: 0
  end
end
