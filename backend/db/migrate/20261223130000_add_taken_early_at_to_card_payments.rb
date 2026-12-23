# When Airwallex took the money for a lesson still ahead, where HiCoach asked it only to hold it (Payments::TakenEarly).
class AddTakenEarlyAtToCardPayments < ActiveRecord::Migration[8.1]
  def change
    add_column :card_payments, :taken_early_at, :datetime
  end
end
