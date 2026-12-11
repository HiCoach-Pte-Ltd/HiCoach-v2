# When a group class was given its 8 pm check for too few students (GroupClasses::MinimumCheck), as
# window_checked_at says for the second check. The check used to run once, at 8:00 pm: on the test
# site the server was off then on 10 Dec 2026, and a class nobody was in stayed open. Now the job
# runs every 5 minutes and gives the check to each class that is due one and hasn't had it.
class AddNightCheckedAtToGroupClasses < ActiveRecord::Migration[8.1]
  def change
    add_column :group_classes, :night_checked_at, :datetime
  end
end
