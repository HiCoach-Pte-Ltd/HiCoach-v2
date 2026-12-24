# When the student's bank took the money of a dispute: a refund settled by hand after that may have been settled with the
# bank's money (Payments::Chargeback.bank_has).
class AddTakenAtToCardDisputes < ActiveRecord::Migration[8.1]
  def change
    add_column :card_disputes, :taken_at, :datetime
  end
end
