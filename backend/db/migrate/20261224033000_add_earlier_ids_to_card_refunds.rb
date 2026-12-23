# What the tries before this one were called at Airwallex: for each its own id and the request_id it was asked for with.
# Staff sent the refund again, and Airwallex's list still has the first. failed_at: when it was last heard to have failed,
# also after it was sent again. That day's comparison asks whether the money came back (Payments::CompareBooks).
class AddEarlierIdsToCardRefunds < ActiveRecord::Migration[8.1]
  def change
    add_column :card_refunds, :earlier_ids, :string, array: true, default: [], null: false
    add_column :card_refunds, :failed_at, :datetime
    reversible { |to| to.up { execute "UPDATE card_refunds SET failed_at = updated_at WHERE status = 'failed'" } }
  end
end
