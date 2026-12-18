# How each past day of a coach's open hours was used, hour by hour (Coach::DayHours; Joshua, 17 Dec
# 2026: a coach's past stats show their diary as it was on the day). Seconds in each of the day's 24
# Singapore hours. busy_seconds is open time their calendar made unavailable, with no lesson in it: a
# total only, never the times themselves.
class CreateCoachDayHours < ActiveRecord::Migration[8.1]
  def change
    create_table :coach_day_hours, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.date :on, null: false
      t.integer :lessons_seconds, array: true, null: false
      t.integer :travel_seconds, array: true, null: false
      t.integer :free_seconds, array: true, null: false
      t.integer :busy_seconds, array: true, null: false
      t.timestamps
    end
    add_index :coach_day_hours, %i[coach_profile_id on], unique: true
  end
end
