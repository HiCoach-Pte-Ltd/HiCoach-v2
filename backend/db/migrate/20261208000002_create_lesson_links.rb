# Lesson links (spec, "Payment links" and "Lesson links and Invite: answers of 7 Dec 2026"). The coach
# sends a one-off lesson or a series as a private link; the lesson (or the series and its first weeks)
# waits for the student until they confirm. A link for a "New student" has no payer until someone opens
# it and claims it, so a lesson or series waiting for the student may have no payer yet.
class CreateLessonLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :lesson_links, id: :uuid do |t|
      t.string :code, null: false
      t.references :coach_profile, type: :uuid, null: false, foreign_key: true
      t.references :lesson, type: :uuid, foreign_key: true
      t.references :recurring_series, type: :uuid, foreign_key: true
      t.boolean :for_child, null: false, default: false
      t.string :place_chosen_by, null: false, default: "coach"
      t.references :claimed_by, type: :uuid, foreign_key: { to_table: :users }
      t.datetime :claimed_at
      t.string :closed_reason
      t.timestamps
    end
    add_index :lesson_links, :code, unique: true

    change_column_null :lessons, :payer_id, true
    change_column_null :recurring_series, :payer_id, true
  end
end
