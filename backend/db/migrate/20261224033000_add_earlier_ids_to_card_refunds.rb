# What the tries before this one were called at Airwallex: its own ids and the request_ids they were asked for with.
# Staff sent the refund again, last at sent_again_at, and Airwallex's list still has the first (Payments::CompareBooks).
class AddEarlierIdsToCardRefunds < ActiveRecord::Migration[8.1]
  def change
    add_column :card_refunds, :earlier_ids, :string, array: true, default: [], null: false
    add_column :card_refunds, :sent_again_at, :datetime
  end
end
