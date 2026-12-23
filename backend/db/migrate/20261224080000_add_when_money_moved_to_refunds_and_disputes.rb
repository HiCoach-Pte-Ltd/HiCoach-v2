# When a refund left Airwallex, and when a student's bank took a disputed payment and gave it back: for the month's
# figures (Admin::MonthFigures).
class AddWhenMoneyMovedToRefundsAndDisputes < ActiveRecord::Migration[8.1]
  def change
    add_column :card_refunds, :sent_at, :datetime
    add_column :card_disputes, :taken_at, :datetime
    add_column :card_disputes, :returned_at, :datetime
  end
end
