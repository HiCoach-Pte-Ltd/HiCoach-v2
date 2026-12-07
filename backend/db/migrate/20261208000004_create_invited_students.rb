# The students a coach invites to their booking page by WhatsApp (spec, "Lesson links and Invite:
# answers of 7 Dec 2026"): kept so "Sent" shows on any device, and cleared 90 days after being added.
class CreateInvitedStudents < ActiveRecord::Migration[8.1]
  def change
    create_table :invited_students, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.string :name, null: false
      t.string :mobile, null: false
      t.datetime :sent_at
      t.timestamps
    end
    add_index :invited_students, :created_at
  end
end
