# The distance charge of someone whose card Airwallex charged early for an open lesson link, when the coach has moved the
# lesson to another place since: they keep it, and anyone else pays the lesson's own (Payments::TakenEarly.agreed).
class AddAgreedSurchargeToCardPayments < ActiveRecord::Migration[8.1]
  def change
    add_column :card_payments, :agreed_surcharge_cents, :integer
    add_column :card_payments, :agreed_surcharge_km, :integer
  end
end
