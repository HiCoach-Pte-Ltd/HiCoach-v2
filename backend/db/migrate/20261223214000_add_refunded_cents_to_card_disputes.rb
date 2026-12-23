# What HiCoach refunded in Airwallex's web app for a bank's enquiry it accepted, as Airwallex says
# (Payments::Chargeback#record_refund).
class AddRefundedCentsToCardDisputes < ActiveRecord::Migration[8.1]
  def change
    add_column :card_disputes, :refunded_cents, :integer, null: false, default: 0
  end
end
