# When the student's bank took the money of a dispute: what HiCoach still held of the payment then pays first
# (Payments::Chargeback.held_cents).
class AddTakenAtToCardDisputes < ActiveRecord::Migration[8.1]
  def change
    add_column :card_disputes, :taken_at, :datetime
  end
end
