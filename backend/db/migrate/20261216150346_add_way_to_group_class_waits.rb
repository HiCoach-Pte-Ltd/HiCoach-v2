# The waiting list's two choices (spec, "The waiting list: two choices", Joshua, 11 Dec 2026): each
# place in line either joins automatically or is told when there's a place. Places in line from
# before keep joining automatically, as the single list did. told_at: when they were last told that a
# place is open.
class AddWayToGroupClassWaits < ActiveRecord::Migration[8.1]
  def change
    add_column :group_class_waits, :way, :string, null: false, default: "automatic"
    add_column :group_class_waits, :told_at, :datetime
  end
end
