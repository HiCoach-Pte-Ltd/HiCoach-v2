# The admin panel's coaches piece (spec, "Admin panel sign-in", Decided by Joshua 9 Dec 2026).
# - The verified badge: given by staff on their own judgement with a note of what they checked, and
#   taken away with a reason. coach_profiles holds the badge now; coach_verifications keeps every
#   giving and taking away.
# - Penalty points staff add (reason "added_by_staff", with a note) and remove (the row stays, with
#   who, when and why).
# - A reported chat marked as dealt with.
class AddAdminCoachControls < ActiveRecord::Migration[8.1]
  def change
    add_column :coach_profiles, :verified_at, :datetime

    create_table :coach_verifications, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.references :staff, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.string :action, null: false
      t.text :note, null: false
      t.datetime :created_at, null: false
    end

    add_reference :penalty_points, :added_by, type: :uuid, foreign_key: { to_table: :users }
    add_column :penalty_points, :note, :text
    add_column :penalty_points, :removed_at, :datetime
    add_reference :penalty_points, :removed_by, type: :uuid, foreign_key: { to_table: :users }
    add_column :penalty_points, :removed_note, :text

    add_column :chat_reports, :dealt_with_at, :datetime
    add_reference :chat_reports, :dealt_with_by, type: :uuid, foreign_key: { to_table: :users }
  end
end
