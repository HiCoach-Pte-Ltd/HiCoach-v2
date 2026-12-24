# What staff say they gave back in Stripe for a lesson the old app was paid for (OldAppRefund). Nothing here moves money.
class CreateOldAppRefunds < ActiveRecord::Migration[8.1]
  def change
    create_table :old_app_refunds, id: :uuid do |t|
      t.references :lesson, type: :uuid, null: false, foreign_key: true
      t.integer :amount_cents, null: false
      t.datetime :given_back_at, null: false
      t.references :given_back_by, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.datetime :undone_at
      t.references :undone_by, type: :uuid, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :old_app_refunds, :lesson_id, unique: true, where: "undone_at IS NULL", name: "index_old_app_refunds_one_standing"
  end
end
