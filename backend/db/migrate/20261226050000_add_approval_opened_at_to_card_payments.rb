# When the student opened the bank's approval page for a payment (Payments::Approval#start). Until HiCoach lets it go, the
# bank can take its money, also once the lesson is called off. Nil for a hold HiCoach asked for itself.
class AddApprovalOpenedAtToCardPayments < ActiveRecord::Migration[8.1]
  def change
    add_column :card_payments, :approval_opened_at, :datetime
  end
end
