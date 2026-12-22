# A card saved through Apple Pay ("apple_pay"); null for one typed into the card form.
class AddWalletToPaymentCards < ActiveRecord::Migration[8.1]
  def change
    add_column :payment_cards, :wallet, :string
  end
end
