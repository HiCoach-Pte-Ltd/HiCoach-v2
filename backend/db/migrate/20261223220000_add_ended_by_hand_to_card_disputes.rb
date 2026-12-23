# A bank's enquiry Airwallex never says the end of, which staff ended: who, when, what they checked, and the stage and
# status it had then (CardDispute#ended_by_hand?).
class AddEndedByHandToCardDisputes < ActiveRecord::Migration[8.1]
  def change
    add_reference :card_disputes, :ended_by, type: :uuid, foreign_key: { to_table: :users }
    add_column :card_disputes, :ended_at, :datetime
    add_column :card_disputes, :ended_note, :string
    add_column :card_disputes, :ended_as, :string
  end
end
