# When a background job last finished a run, so the admin panel can warn when one has stopped
# (decided by Joshua, 9 Dec 2026: the card holds check).
class CreateJobRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :job_runs, id: :uuid do |t|
      t.string :name, null: false
      t.datetime :finished_at, null: false
      t.timestamps
    end
    add_index :job_runs, :name, unique: true
  end
end
