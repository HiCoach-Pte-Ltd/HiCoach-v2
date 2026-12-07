# The coach's photo and showcase video (spec, "Coach set-up, 7 Dec 2026"), kept in a private Cloud
# Storage bucket: each column is the object's name there. photo_url stays for photos from elsewhere
# (the v1 import); an uploaded photo takes its place.
class AddCoachMedia < ActiveRecord::Migration[8.1]
  def change
    change_table :coach_profiles, bulk: true do |t|
      t.string :photo_key
      t.string :video_key
    end
  end
end
