# A weekly lesson the coach booked as confirmed (spec, "Lessons the coach confirms: weekly lessons
# too"): when the one who pays was told. Its weeks the credit doesn't cover go to the saved card, or
# out as lesson links when there is none.
class AddCoachConfirmedAtToRecurringSeries < ActiveRecord::Migration[8.1]
  def change
    add_column :recurring_series, :coach_confirmed_at, :datetime
  end
end
