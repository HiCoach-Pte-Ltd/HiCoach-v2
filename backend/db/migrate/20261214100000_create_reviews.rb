# Reviews of a coach (slice 11, piece 4; spec, "Find a coach, 14 Dec 2026"): 1 to 5 stars and, if the
# author wants, up to 600 characters of words, by the login who pays (author). One for each author and
# coach: the unique index keeps a request sent twice at once to one row. updated_at is the date it was
# last changed. hidden_at, hidden_by and hidden_reason are for staff hiding one (piece 5).
class CreateReviews < ActiveRecord::Migration[8.1]
  def change
    create_table :reviews, id: :uuid do |t|
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true, index: false
      t.references :author, type: :uuid, null: false, foreign_key: { to_table: :users }
      t.integer :stars, null: false
      t.text :words
      t.datetime :hidden_at
      t.references :hidden_by, type: :uuid, foreign_key: { to_table: :users }, index: false
      t.text :hidden_reason
      t.timestamps
    end
    add_index :reviews, %i[coach_profile_id author_id], unique: true
    add_check_constraint :reviews, "stars BETWEEN 1 AND 5", name: "reviews_stars"
    add_check_constraint :reviews, "char_length(words) <= 600", name: "reviews_words"

    # The coach's switch for the notice of a new review (Notifications settings), on until turned off.
    add_column :coach_profiles, :review_notices, :boolean, default: true, null: false
  end
end
