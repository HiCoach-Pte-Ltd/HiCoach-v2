# When a background job last finished a run (decided by Joshua, 9 Dec 2026): every admin page
# warns while the card holds check is late (Admin::BaseController#holds_warning), since a lesson
# can end up unpaid only when that check isn't running. One row a job, by name.
# And until when the comparison with Airwallex's list has come (BooksJob).
class JobRun < ApplicationRecord
  def self.finished!(name, at:) = upsert({ name: name, finished_at: at }, unique_by: :name)

  def self.finished_at(name) = find_by(name: name)&.finished_at
end
