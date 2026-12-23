# What HiCoach refunded in Airwallex's web app for a bank's enquiry it accepted, which of Airwallex's
# refunds they were, and who recorded it (Payments::Chargeback#record_refund).
class AddRefundedCentsToCardDisputes < ActiveRecord::Migration[8.1]
  def change
    add_column :card_disputes, :refunded_cents, :integer, null: false, default: 0
    add_column :card_disputes, :recorded_refund_ids, :string, array: true, null: false, default: []
    add_column :card_disputes, :refund_recorded_at, :datetime
    add_reference :card_disputes, :refund_recorded_by, type: :uuid, foreign_key: { to_table: :users }
  end
end
