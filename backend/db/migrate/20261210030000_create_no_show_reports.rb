# A student's report that the coach didn't show up, which the coach agrees to or says no to (spec,
# "Weather reports, coach no-show and contests", Joshua, 10 Dec 2026).
class CreateNoShowReports < ActiveRecord::Migration[8.1]
  def change
    create_table :no_show_reports, id: :uuid do |t|
      t.references :lesson, type: :uuid, null: false, foreign_key: true, index: { unique: true }
      t.references :reported_by, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.datetime :reported_at, null: false
      t.string :status, null: false, default: "waiting"
      t.datetime :answered_at
      t.references :answered_by, type: :uuid, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :no_show_reports, :status
  end
end
