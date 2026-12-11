# Staff stopping a student's login from booking (spec, "Admin panel sign-in", students piece,
# decided by Joshua on 9 Dec 2026): who set it, when and why, and who lifted it and when.
class CreateBookingStops < ActiveRecord::Migration[8.1]
  def change
    create_table :booking_stops, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: true, index: false
      t.references :stopped_by, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.text :reason, null: false
      t.datetime :stopped_at, null: false
      t.references :lifted_by, type: :uuid, foreign_key: { to_table: :users }
      t.datetime :lifted_at
      t.timestamps
    end
    add_index :booking_stops, :user_id
    add_index :booking_stops, :user_id, unique: true, where: "lifted_at IS NULL", name: "index_booking_stops_one_standing"
  end
end
