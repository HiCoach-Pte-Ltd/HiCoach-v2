# Where a coach's trips start is picked from Google's suggestions like a lesson's place (spec,
# "Lesson places from Google Maps, 8 Dec 2026"), so it has a map position to measure distances
# from. trips_start_from stays: it is the words shown, and all there is for a start typed before
# places were picked.
class AddTripsStartPlaceToCoachProfiles < ActiveRecord::Migration[8.1]
  def change
    add_reference :coach_profiles, :trips_start_place, type: :uuid, foreign_key: { to_table: :places }
  end
end
