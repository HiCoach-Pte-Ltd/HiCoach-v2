# The refund that sends money that paid for nothing back to the card (LeftOverPayment, decision M126).
class AddCardRefundToLeftOverPayments < ActiveRecord::Migration[8.1]
  def change
    add_reference :left_over_payments, :card_refund, type: :uuid, foreign_key: true, index: { unique: true }
  end
end
