# When the coach recorded that the student didn't show up (Joshua, 21 Dec 2026; StudentNoShows). Empty
# for a lesson with nothing recorded, and again once the coach takes it back.
class AddStudentNoShowAtToLessons < ActiveRecord::Migration[8.1]
  def change
    add_column :lessons, :student_no_show_at, :datetime
  end
end
