# A student's weather report, which the coach agrees to or says no to (spec, "Reports and contests"
# and "Weather reports, coach no-show and contests", Joshua, 10 Dec 2026). stopped_at is empty for a
# report made before the lesson starts, which asks for a weather cancellation.
class CreateStudentWeatherReports < ActiveRecord::Migration[8.1]
  def change
    create_table :student_weather_reports, id: :uuid do |t|
      t.references :lesson, type: :uuid, null: false, foreign_key: true, index: { unique: true }
      t.references :reported_by, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.datetime :stopped_at
      t.datetime :reported_at, null: false
      t.string :status, null: false, default: "waiting"
      t.datetime :answered_at
      t.references :answered_by, type: :uuid, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :student_weather_reports, :status
  end
end
