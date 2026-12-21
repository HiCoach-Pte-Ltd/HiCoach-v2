# A coach's own promo code can be for new students only (spec, "Promo codes", rule 13): people who aren't on
# the coach's Students list yet. A HiCoach code has no such choice until Joshua says what "new" means there.
class AddNewStudentsOnlyToPromoCodes < ActiveRecord::Migration[8.1]
  def change
    add_column :promo_codes, :new_students_only, :boolean, null: false, default: false
  end
end
