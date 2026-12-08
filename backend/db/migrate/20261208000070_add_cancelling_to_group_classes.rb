# Leaving and cancelling a group class (spec, "Group classes", answers of 8 Dec 2026). A class is
# cancelled by the coach, by the coach's holiday, or at 8 pm the night before when too few students
# are in it (cancelled_reason). A student who gives up a place, or a weekly class as a whole, keeps
# the row with when they left: late-leaving charges are decided with payments.
class AddCancellingToGroupClasses < ActiveRecord::Migration[8.1]
  def change
    add_column :group_classes, :cancelled_reason, :string
    add_column :group_classes, :cancelled_at, :datetime
    add_column :group_class_places, :cancelled_at, :datetime
    add_column :group_class_members, :cancelled_at, :datetime
  end
end
