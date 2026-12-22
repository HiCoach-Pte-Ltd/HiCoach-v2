# A try for one week of a weekly class keeps that it was for one week, while the card is held or the bank is
# asked: finished later, it never becomes a place every week (GroupClasses::Join).
class AddOneWeekToGroupClassPlaces < ActiveRecord::Migration[8.1]
  def change
    add_column :group_class_places, :one_week, :boolean, null: false, default: false
  end
end
