# The pictures of a coach's ID, until staff have looked at them (Coach::IdPictures; D132, Joshua, 26 Dec 2026). The files are
# in the private bucket for IDs. Nothing that is written on the card is kept here.
class CreateIdPictures < ActiveRecord::Migration[8.1]
  def change
    create_table :id_pictures, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.string :side, null: false
      t.string :key, null: false
      t.string :content_type, null: false
      t.datetime :sent_at
      t.datetime :delete_at
      t.datetime :created_at, null: false
    end
  end
end
