# When each refund of an enquiry was recorded, and how much it was (CardDispute#refunds_recorded).
class AddRecordedRefundsToCardDisputes < ActiveRecord::Migration[8.1]
  def change
    add_column :card_disputes, :recorded_refunds, :jsonb, null: false, default: []
  end
end
