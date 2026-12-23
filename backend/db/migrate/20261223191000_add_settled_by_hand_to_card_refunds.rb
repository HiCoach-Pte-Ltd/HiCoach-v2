# A refund that didn't go through, which staff settled by hand: who, when, and what they checked (CardRefund).
class AddSettledByHandToCardRefunds < ActiveRecord::Migration[8.1]
  def change
    add_reference :card_refunds, :settled_by, type: :uuid, foreign_key: { to_table: :users }
    add_column :card_refunds, :settled_at, :datetime
    add_column :card_refunds, :settled_note, :string
  end
end
