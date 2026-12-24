# The distance charge in what a lesson's payment asks for: the place, and so the charge, can change after the card was charged.
class AddSurchargeCentsToCardPayments < ActiveRecord::Migration[8.1]
  def change
    add_column :card_payments, :surcharge_cents, :integer
  end
end
