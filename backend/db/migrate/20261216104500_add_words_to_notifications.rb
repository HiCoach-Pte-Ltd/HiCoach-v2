# A notice's title and words as they were when it was sent (Notify.record keeps them once the change it
# tells of is saved). Push::Words wrote them afresh each time the list of notices was read, from the
# lesson as it was then, so a lesson moved later changed what an earlier notice said. Rows from before
# this column have none and are still worded from the lesson as it is now.
class AddWordsToNotifications < ActiveRecord::Migration[8.1]
  def change
    add_column :notifications, :title, :string
    add_column :notifications, :body, :text
  end
end
