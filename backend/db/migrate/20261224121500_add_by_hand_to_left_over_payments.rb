# Money staff had given the student by hand before the rest of it came back from the bank (LeftOverPayment).
class AddByHandToLeftOverPayments < ActiveRecord::Migration[8.1]
  def change
    add_column :left_over_payments, :by_hand_cents, :integer, null: false, default: 0
    add_column :left_over_payments, :by_hand_at, :datetime
  end
end
