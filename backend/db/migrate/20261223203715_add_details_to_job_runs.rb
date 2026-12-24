# What a run of a job couldn't do, for the admin panel's "Timed work" page (KeepsFailures).
class AddDetailsToJobRuns < ActiveRecord::Migration[8.1]
  def change
    add_column :job_runs, :details, :jsonb, null: false, default: {}
  end
end
