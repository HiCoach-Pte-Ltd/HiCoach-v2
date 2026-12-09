# Another time for a skipped week (spec, "Picking another time for a skipped week", 9 Dec 2026): the
# lesson asked for in its place is a booking that names the weekly lesson and the week it makes
# up, and can offer several times, of which the coach picks one.
class AddMakeUpLessons < ActiveRecord::Migration[8.1]
  def change
    add_reference :lessons, :make_up_series, type: :uuid, foreign_key: { to_table: :recurring_series }
    add_column :lessons, :make_up_usual_starts_at, :datetime
    create_table :booking_times, id: :uuid do |t|
      t.references :lesson, type: :uuid, null: false, foreign_key: true
      t.datetime :starts_at, null: false
      t.datetime :ends_at, null: false
      t.timestamps
    end
  end
end
