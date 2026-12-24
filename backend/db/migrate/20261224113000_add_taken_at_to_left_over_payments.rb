# When Airwallex took money that turned out to pay for nothing, where HiCoach knows it (LeftOverPayment). The record itself is
# made when the place is given up, which can be days after. Older rows have none.
class AddTakenAtToLeftOverPayments < ActiveRecord::Migration[8.1]
  def change = add_column(:left_over_payments, :taken_at, :datetime)
end
