# What staff did in the admin panel that no other record keeps (StaffAction).
class CreateStaffActions < ActiveRecord::Migration[8.1]
  def change
    create_table :staff_actions, id: :uuid do |t|
      t.references :staff, null: false, type: :uuid, foreign_key: { to_table: :users }
      t.references :coach_profile, type: :uuid, foreign_key: true
      t.string :words, null: false
      t.datetime :created_at, null: false, index: true
    end
  end
end
