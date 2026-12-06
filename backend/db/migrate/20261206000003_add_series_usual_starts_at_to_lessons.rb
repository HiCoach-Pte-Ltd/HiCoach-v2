# A series lesson knows which week of its series it is: the week's usual start (before any period
# change or move). It stays the same when the lesson moves, so a week is never created twice.
class AddSeriesUsualStartsAtToLessons < ActiveRecord::Migration[8.1]
  def change
    add_column :lessons, :series_usual_starts_at, :datetime
    add_index :lessons, [ :recurring_series_id, :series_usual_starts_at ], unique: true,
              where: "series_usual_starts_at IS NOT NULL", name: "index_lessons_on_series_week"
  end
end
