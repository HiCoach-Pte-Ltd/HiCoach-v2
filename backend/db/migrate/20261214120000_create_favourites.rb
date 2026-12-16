# Favourite coaches (slice 11, piece 7; spec, "Find a coach, 14 Dec 2026"): a login keeps a coach in "Your
# favourites" with the heart. One row for each login and coach: the unique index keeps a request sent twice at
# once to one row. Nothing else is kept; removing the heart deletes the row.
class CreateFavourites < ActiveRecord::Migration[8.1]
  def change
    create_table :favourites, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: true, index: false
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.datetime :created_at, null: false
    end
    add_index :favourites, %i[user_id coach_profile_id], unique: true
  end
end
