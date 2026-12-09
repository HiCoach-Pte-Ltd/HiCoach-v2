# A child is added with a name and a birth year (spec, "Student side", 8 Dec 2026), so a coach can
# see the age the child reaches this year. Empty for adults, and for children added before this.
class AddBirthYearToLearners < ActiveRecord::Migration[8.1]
  def change
    add_column :learners, :birth_year, :integer
  end
end
