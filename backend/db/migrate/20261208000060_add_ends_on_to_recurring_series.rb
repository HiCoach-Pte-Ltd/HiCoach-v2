# A weekly lesson can stop (spec, "Weekly classes", 8 Dec 2026): when one of the coach's weekly
# group classes starts later at its time, the lesson runs in the weeks before the class's first
# date and ends there. ends_on is the usual date of its last week; null runs until it is cancelled.
class AddEndsOnToRecurringSeries < ActiveRecord::Migration[8.1]
  def change
    add_column :recurring_series, :ends_on, :date
  end
end
