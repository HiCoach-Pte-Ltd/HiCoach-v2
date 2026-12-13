# When each thing waiting on an answer was last reminded to each person (slice 8, piece 6;
# Reminders::Run). kind names what record_id is (a Reminders::Thing kind: booking, series, reschedule,
# weather, no_show, lost_hold, late_cancel, link or move), so no foreign key: a row whose thing stops
# waiting is left behind and deleted a week later by the run itself. reminded_at is the moment of the
# schedule last reminded for; updated_at is when that push went.
class CreateReminders < ActiveRecord::Migration[8.1]
  def change
    create_table :reminders, id: :uuid do |t|
      t.string :kind, null: false
      t.uuid :record_id, null: false
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.datetime :reminded_at, null: false
      t.timestamps
      t.index %i[kind record_id user_id], unique: true
      t.index :reminded_at
    end
  end
end
