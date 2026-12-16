# The waiting list's two choices (spec, "The waiting list: two choices", Joshua, 11 Dec 2026).
# way: how a learner waits, "automatic" (Join automatically) or "tell_me" (Tell me when there's a place).
# A place in line from before this is "automatic", which is how the single list worked (Recommended:
# Claude's choice, 16 Dec 2026).
# told_at: when they were last told a place is open, so each opening is said once.
# A weekly class now has a list for each week: a place in line for a weekly class as a whole moves to the
# list of its next class to come, and ends when there is none.
class WaitingListTwoChoices < ActiveRecord::Migration[8.1]
  def up
    add_column :group_class_waits, :way, :string, null: false, default: "automatic"
    add_column :group_class_waits, :told_at, :datetime
    execute <<~SQL.squish
      UPDATE group_class_waits SET group_class_series_id = NULL, group_class_id = next_class.id
      FROM (SELECT DISTINCT ON (group_class_series_id) id, group_class_series_id FROM group_classes
            WHERE status = 'open' AND starts_at > now() AND group_class_series_id IS NOT NULL
            ORDER BY group_class_series_id, starts_at) next_class
      WHERE group_class_waits.status = 'waiting' AND group_class_waits.group_class_series_id = next_class.group_class_series_id
    SQL
    execute "UPDATE group_class_waits SET status = 'closed', ended_at = now() WHERE status = 'waiting' AND group_class_series_id IS NOT NULL"
  end

  # The places in line stay with the week they moved to.
  def down
    remove_column :group_class_waits, :told_at
    remove_column :group_class_waits, :way
  end
end
