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

  # Back to one list for a weekly class, where everyone in line joins automatically. Someone who
  # picked "Tell me" comes off the list, so the old code never holds their card; someone in line for
  # two weeks of one weekly class keeps their earliest place. Waits the up closed stay closed.
  def down
    execute "UPDATE group_class_waits SET status = 'closed', ended_at = now(), updated_at = now() WHERE way = 'tell' AND status = 'waiting'"
    add_reference :group_class_waits, :group_class_series, foreign_key: true, type: :uuid
    change_column_null :group_class_waits, :group_class_id, true
    execute <<~SQL.squish
      UPDATE group_class_waits w SET group_class_series_id = c.group_class_series_id, group_class_id = NULL
      FROM group_classes c WHERE c.id = w.group_class_id AND c.group_class_series_id IS NOT NULL
    SQL
    execute <<~SQL.squish
      UPDATE group_class_waits w SET status = 'closed', ended_at = now(), updated_at = now()
      WHERE w.status = 'waiting' AND w.group_class_series_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM group_class_waits e WHERE e.group_class_series_id = w.group_class_series_id AND e.learner_id = w.learner_id
        AND e.status = 'waiting' AND (e.created_at, e.id) < (w.created_at, w.id))
    SQL
    add_index :group_class_waits, %i[group_class_series_id learner_id], unique: true, where: "status = 'waiting'",
                                                                         name: "index_group_class_waits_on_series_and_learner"
    remove_column :group_class_waits, :told_at
    remove_column :group_class_waits, :way
  end
end
