# When a background job last finished a run (decided by Joshua, 9 Dec 2026): every admin page
# warns while the card holds check is late (Admin::BaseController#holds_warning), since a lesson
# can end up unpaid only when that check isn't running. One row a job, by name.
# And when a message from Airwallex was last taken in and last refused, and what staff were told of, so that it is told once
# (MoneyWatchJob, StuckMoneyJob).
# And what the last runs of the money jobs couldn't do (KeepsFailures), in details.
# And until when the comparison with Airwallex's list has come (BooksJob).
class JobRun < ApplicationRecord
  def self.finished!(name, at:) = upsert({ name: name, finished_at: at }, unique_by: :name)

  # A job's last run, and the records it hasn't been able to do in any run since the row was made (KeepsFailures).
  def self.keep!(name, at:, details:)
    upsert({ name: name, finished_at: at, details: details, created_at: at }, unique_by: :name, update_only: %i[finished_at details])
  end

  def self.run_name(job) = "run #{job}"
  def self.run_of(job) = find_by(name: run_name(job))
  def self.failing_name(job, type, id) = "failing #{job} #{type} #{id}"
  def self.failing(job = nil) = where("name LIKE ?", [ "failing", job, "%" ].compact.join(" "))

  # Those of these records staff weren't told of yet as this; told! remembers that they were.
  def self.untold(what, records) = records.reject { finished_at("told_#{what}_#{_1.id}") }
  def self.told!(what, records) = records.each { finished!("told_#{what}_#{_1.id}", at: Time.current) }

  def self.finished_at(name) = find_by(name: name)&.finished_at
end
