# When the student's bank took the money of a dispute: what HiCoach still held of the payment then pays first
# (Payments::Chargeback.held_cents). And what staff had given the student of money that is listed again (LeftOverPayment#list_again).
class AddTakenAtToCardDisputes < ActiveRecord::Migration[8.1]
  def change
    add_column :card_disputes, :taken_at, :datetime
    add_column :left_over_payments, :by_hand_cents, :integer, default: 0, null: false
    add_column :left_over_payments, :by_hand_at, :datetime
  end
end
