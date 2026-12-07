# The reason a coach types when cancelling for "Other" (spec, "Decisions from the plan review,
# 7 Dec 2026"): the student sees it, and so does HiCoach in the admin panel.
class AddNoteToCancellations < ActiveRecord::Migration[8.1]
  def change
    add_column :cancellations, :note, :text
  end
end
