# A place from a class's waiting list whose hour to give it up free starts when the notice about it reaches the payer
# (GroupClasses::GivePlaces.notice_reached). True until it has; places from before this have their hour already.
class AddFreeFromNoticeToGroupClassPlaces < ActiveRecord::Migration[8.1]
  def change = add_column(:group_class_places, :free_from_notice, :boolean, null: false, default: false)
end
