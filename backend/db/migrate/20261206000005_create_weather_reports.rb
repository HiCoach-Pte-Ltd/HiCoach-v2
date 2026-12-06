# A coach's weather report for a lesson that weather stopped: when play stopped, the step the time
# played was rounded up with (a snapshot of the coach's setting), the minutes played and not played,
# and any credit the coach gave back on top (a waiver, as on a cancellation).
class CreateWeatherReports < ActiveRecord::Migration[8.1]
  def change
    create_table :weather_reports, id: :uuid do |t|
      t.references :lesson, type: :uuid, null: false, foreign_key: true, index: { unique: true }
      t.references :reported_by, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.datetime :stopped_at, null: false
      t.integer :step_minutes, null: false
      t.integer :played_minutes, null: false
      t.integer :unplayed_minutes, null: false
      t.integer :waived_minutes
      t.datetime :waived_at
      t.references :waived_by, type: :uuid, null: true, foreign_key: { to_table: :users }
      t.datetime :reported_at, null: false
      t.timestamps
    end
  end
end
