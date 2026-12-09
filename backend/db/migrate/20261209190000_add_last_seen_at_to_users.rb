# When someone last used the app or the student pages, for the admin panel's Students page
# (decided by Joshua, 9 Dec 2026). Recorded at most once an hour.
class AddLastSeenAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :last_seen_at, :datetime
  end
end
