# Why a coach isn't able to make a class they cancel (Joshua, 11 Dec 2026): one of
# Cancellation::DETAILS, as on a lesson, or nil. It takes over from the typed cancelled_note, which
# stays for the classes cancelled before.
class AddCancelledDetailToGroupClasses < ActiveRecord::Migration[8.1]
  def change
    add_column :group_classes, :cancelled_detail, :string
  end
end
