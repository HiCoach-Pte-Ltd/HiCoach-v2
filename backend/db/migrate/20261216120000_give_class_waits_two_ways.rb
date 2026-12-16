# The waiting list's two choices (spec, "The waiting list: two choices", Joshua, 11 Dec 2026).
#
# - way: "automatic" (the place is theirs when one opens, as the list was built) or "tell" (they are
#   only told). Everyone in line already keeps "automatic".
# - told_at: when someone was told of the place that is open now; empty again once the class is full.
# - A weekly class has a list for each week, so a place in line is always in one class. A place in
#   line for a weekly class as a whole moves to its next class to come; with none, it has ended.
class GiveClassWaitsTwoWays < ActiveRecord::Migration[8.1]
  def up
    add_column :group_class_waits, :way, :string, null: false, default: "automatic"
    add_column :group_class_waits, :told_at, :datetime

    next_class = "SELECT c.id FROM group_classes c WHERE c.group_class_series_id = w.group_class_series_id %s LIMIT 1"
    to_come = format(next_class, "AND c.status = 'open' AND c.starts_at > now() ORDER BY c.starts_at")
    execute <<~SQL.squish
      UPDATE group_class_waits w SET status = 'closed', ended_at = now(), updated_at = now()
      WHERE w.group_class_series_id IS NOT NULL AND w.status = 'waiting' AND NOT EXISTS (#{to_come})
    SQL
    execute <<~SQL.squish
      UPDATE group_class_waits w
      SET group_class_id = COALESCE((#{to_come}), (#{format(next_class, 'ORDER BY c.starts_at DESC')}))
      WHERE w.group_class_series_id IS NOT NULL
    SQL
    # A weekly class with no class at all has nothing a place in line could be in.
    execute "DELETE FROM group_class_waits WHERE group_class_id IS NULL"

    remove_index :group_class_waits, name: "index_group_class_waits_on_series_and_learner"
    remove_reference :group_class_waits, :group_class_series, foreign_key: true, type: :uuid
    change_column_null :group_class_waits, :group_class_id, false
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
