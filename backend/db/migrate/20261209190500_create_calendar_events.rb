# Lessons and group classes HiCoach writes into a "HiCoach" calendar in the coach's Google Calendar
# (spec, "Google Calendar sync", 9 Dec 2026): the calendar, and each event as HiCoach last wrote it,
# so that an event the coach deleted or changed in Google Calendar can be told from HiCoach's own.
class CreateCalendarEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :calendar_connections, :hicoach_calendar_id, :string

    create_table :calendar_events, id: :uuid do |t|
      t.references :calendar_connection, type: :uuid, null: false, foreign_key: true
      t.string :record_type, null: false
      t.uuid :record_id, null: false
      t.string :google_event_id, null: false
      t.jsonb :written, default: {}, null: false
      t.timestamps
    end
    add_index :calendar_events, %i[calendar_connection_id record_type record_id], unique: true,
                                                                                  name: "index_calendar_events_on_record"
  end
end
