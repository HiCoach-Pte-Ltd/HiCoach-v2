# Staff settling an unpaid lesson from the admin panel (decided by Joshua, 9 Dec 2026): HiCoach
# covering the coach while the student still owes, or the lesson marked as paid outside the app.
class AddSettlingToUnpaidCharges < ActiveRecord::Migration[8.1]
  def change
    change_table :unpaid_charges, bulk: true do |t|
      t.datetime :covered_at
      t.references :covered_by, type: :uuid, foreign_key: { to_table: :users }
      t.string :paid_to
      t.references :marked_paid_by, type: :uuid, foreign_key: { to_table: :users }
    end
  end
end
