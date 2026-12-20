# A promotion banner at the top of Find a coach (spec, "Find a coach, 14 Dec 2026", choice 13; slice 11, piece 10):
# an image staff put up in the admin panel, its words for screen readers, an optional page on hicoach.app (a path,
# so the test site links to itself) and its first and last day in Singapore.
class CreateBanners < ActiveRecord::Migration[8.1]
  def change
    create_table :banners, id: :uuid do |t|
      t.string :image_key, null: false
      t.string :alt_text, null: false
      t.string :link_path
      t.date :starts_on, null: false
      t.date :ends_on, null: false
      t.references :created_by, type: :uuid, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :banners, %i[starts_on ends_on]
  end
end
