# What went back to the card at Airwallex without HiCoach: how much of it a refund already takes into account, and how
# much there was when a disagreement was decided.
class AddByHandCentsToCardRefundsAndDisagreements < ActiveRecord::Migration[8.1]
  def change
    add_column :card_refunds, :by_hand_cents, :integer, null: false, default: 0
    add_column :disagreements, :by_hand_cents, :integer, null: false, default: 0
  end
end
