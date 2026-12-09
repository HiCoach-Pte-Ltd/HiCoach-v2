# Only cards issued in Singapore are taken (decided 9 Dec 2026). The country Airwallex gave for a
# saved card is kept beside it, as a two-letter code ("SG").
class AddIssuerCountryToPaymentCards < ActiveRecord::Migration[8.1]
  def change
    add_column :payment_cards, :issuer_country, :string
  end
end
