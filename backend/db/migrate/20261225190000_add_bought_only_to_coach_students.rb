# Someone who bought a package and hasn't had a lesson booked yet is on the coach's Students list as themselves
# (CoachStudent.bought!).
class AddBoughtOnlyToCoachStudents < ActiveRecord::Migration[8.1]
  def change
    add_column :coach_students, :bought_only, :boolean, null: false, default: false
  end
end
