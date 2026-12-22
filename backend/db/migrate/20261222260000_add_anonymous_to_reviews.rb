# A review whose writer nobody but HiCoach's staff may see (Joshua, 21 Dec 2026; Reviews::Shown). Reviews
# already written keep the writer's name.
class AddAnonymousToReviews < ActiveRecord::Migration[8.1]
  def change
    add_column :reviews, :anonymous, :boolean, default: false, null: false
  end
end
