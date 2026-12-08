# A student's saved card (spec, "HiCoach as the coaches' business tool, 8 Dec 2026" and "Charging and
# credits"). HiCoach never sees or keeps the card number: Airwallex keeps the card and gives HiCoach
# a "consent" id to charge it later, with the brand, last 4 digits and expiry to show. One active
# card per login; a replaced card stays as a record.
class CreatePaymentCards < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :airwallex_customer_id, :string
    add_index :users, :airwallex_customer_id, unique: true

    create_table :payment_cards, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: true
      t.string :consent_id, null: false
      t.string :payment_method_id
      t.string :brand
      t.string :last4, null: false
      t.integer :expiry_month, null: false
      t.integer :expiry_year, null: false
      t.string :status, null: false, default: "active"
      t.datetime :replaced_at
      t.timestamps
    end
    add_index :payment_cards, :consent_id, unique: true
    add_index :payment_cards, :user_id, unique: true, where: "status = 'active'", name: "index_payment_cards_on_active_user"
  end
end
