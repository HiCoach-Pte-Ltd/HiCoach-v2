# A coach who is removed, with students' unused package credit paid back (spec, "A coach who leaves";
# Packages::PayBack).
class AddCoachRemovalPayBack < ActiveRecord::Migration[8.1]
  def change
    add_column :coach_profiles, :removed_at, :datetime
    add_column :credit_batches, :paid_back_minutes, :integer, null: false, default: 0
    add_column :package_purchases, :paid_back_cents, :integer, null: false, default: 0
    add_reference :card_refunds, :package_purchase, type: :uuid, foreign_key: true
  end
end
