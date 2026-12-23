# What the bank asked about when HiCoach accepted its enquiry. The dispute's own amount can change as the bank goes on, and
# this tells the same money taken twice from the rest of it (Payments::Chargeback#in_all, M178).
class AddEnquiredCentsToCardDisputes < ActiveRecord::Migration[8.1]
  def change
    add_column :card_disputes, :enquired_cents, :integer, null: false, default: 0
  end
end
