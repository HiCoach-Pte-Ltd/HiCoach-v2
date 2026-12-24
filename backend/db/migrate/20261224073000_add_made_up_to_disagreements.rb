# What HiCoach paid the coach because its staff sent back too much: how much, why, who and when.
class AddMadeUpToDisagreements < ActiveRecord::Migration[8.1]
  def change
    add_column :disagreements, :made_up_cents, :integer, null: false, default: 0
    add_column :disagreements, :made_up_reason, :text
    add_column :disagreements, :made_up_at, :datetime
    add_reference :disagreements, :made_up_by, type: :uuid, foreign_key: { to_table: :users }
  end
end
