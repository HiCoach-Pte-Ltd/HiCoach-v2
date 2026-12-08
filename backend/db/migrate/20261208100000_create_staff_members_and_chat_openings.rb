# The admin panel (spec, "Admin panel sign-in", 7 and 8 Dec 2026). staff_members is the list of who may
# sign in: a @hicoach.app email, added and removed by staff; a removed row stays so the log still names
# the person. chat_openings logs every chat a staff member opens: who, which chat, when.
class CreateStaffMembersAndChatOpenings < ActiveRecord::Migration[8.1]
  def change
    create_table :staff_members, id: :uuid do |t|
      t.string :email, null: false
      t.references :user, type: :uuid, foreign_key: true
      t.references :added_by, type: :uuid, foreign_key: { to_table: :users }
      t.datetime :removed_at
      t.references :removed_by, type: :uuid, foreign_key: { to_table: :users }
      t.datetime :last_signed_in_at
      t.timestamps
    end
    # One row per email that is on the list now; a removed row doesn't stop the email being added again.
    add_index :staff_members, :email, unique: true, where: "removed_at IS NULL", name: "index_staff_members_on_active_email"

    create_table :chat_openings, id: :uuid do |t|
      t.references :staff, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.references :conversation, type: :uuid, null: false, foreign_key: true
      t.datetime :opened_at, null: false
    end
    add_index :chat_openings, :opened_at
  end
end
