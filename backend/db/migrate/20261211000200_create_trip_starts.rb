# Keeps where a coach's trips started, so a change in Settings doesn't rewrite the past (TripStart).
# For the places already set, when they were set isn't known: they count from the coach's first day.
class CreateTripStarts < ActiveRecord::Migration[8.1]
  def change
    create_table :trip_starts, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true, index: false
      t.references :place, type: :uuid, foreign_key: true
      t.datetime :started_at, null: false
      t.index %i[coach_profile_id started_at]
    end

    reversible do |direction|
      direction.up do
        execute <<~SQL
          INSERT INTO trip_starts (coach_profile_id, place_id, started_at)
          SELECT id, trips_start_place_id, created_at FROM coach_profiles WHERE trips_start_place_id IS NOT NULL
        SQL
      end
    end
  end
end
