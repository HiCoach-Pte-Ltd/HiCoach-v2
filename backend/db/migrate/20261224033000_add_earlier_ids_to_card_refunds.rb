# What the tries before this one were called at Airwallex: its own ids and the request_ids they were asked for with.
# Staff sent the refund again, and Airwallex's list still has the first (Payments::CompareBooks).
class AddEarlierIdsToCardRefunds < ActiveRecord::Migration[8.1]
  def change
    add_column :card_refunds, :earlier_ids, :string, array: true, default: [], null: false
  end
end
