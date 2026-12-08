# Places picked from Google's suggestions (spec, "Lesson places from Google Maps, 8 Dec 2026").
# Google's id may be kept for as long as needed; the position only for 30 days, so it carries the
# time it was fetched. Lessons point at a place in the piece that follows this one.
class CreatePlaces < ActiveRecord::Migration[8.1]
  def change
    create_table :places, id: :uuid do |t|
      t.string :google_place_id, null: false
      t.string :address
      t.decimal :latitude, precision: 9, scale: 6
      t.decimal :longitude, precision: 9, scale: 6
      t.datetime :position_fetched_at
      t.timestamps
    end
    add_index :places, :google_place_id, unique: true
    add_index :places, :position_fetched_at
  end
end
