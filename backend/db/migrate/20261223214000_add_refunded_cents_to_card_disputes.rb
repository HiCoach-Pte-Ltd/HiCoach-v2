# What HiCoach refunded in Airwallex's web app for a bank's enquiry it accepted, which of Airwallex's
# refunds they were, how much of it stands in for a refund of HiCoach's own that failed, and who recorded it
# (Payments::Chargeback#record_refund). Whether HiCoach accepted an enquiry stays known when the bank goes on. Who said
# that there is no refund to record.
class AddRefundedCentsToCardDisputes < ActiveRecord::Migration[8.1]
  def change
    add_column :card_disputes, :refunded_cents, :integer, null: false, default: 0
    add_column :card_disputes, :recorded_refund_ids, :string, array: true, null: false, default: []
    add_column :card_disputes, :refund_recorded_at, :datetime
    add_reference :card_disputes, :refund_recorded_by, type: :uuid, foreign_key: { to_table: :users }
    add_column :card_disputes, :stood_in_cents, :integer, null: false, default: 0
    add_column :card_disputes, :enquiry_accepted, :boolean, null: false, default: false
    add_column :card_disputes, :no_refund_at, :datetime
    add_reference :card_disputes, :no_refund_by, type: :uuid, foreign_key: { to_table: :users }
  end
end
