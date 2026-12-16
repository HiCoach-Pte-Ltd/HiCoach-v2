# A lesson the coach booked as confirmed can be cancelled free by the student until this time, 24
# hours after they were told (spec, "Lessons the coach confirms", 11 Dec 2026). Empty on every other lesson.
class AddFreeCancelUntilToLessons < ActiveRecord::Migration[8.1]
  def change
    add_column :lessons, :free_cancel_until, :datetime
  end
end
