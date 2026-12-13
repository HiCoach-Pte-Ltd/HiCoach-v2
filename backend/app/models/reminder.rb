# When one thing waiting on an answer was last reminded to one person (Reminders::Run). kind is a
# Reminders::Thing kind and record_id that thing's record. Written only by Reminders::Run's claim, with
# insert and update_all, so two runs at once can't both remind.
class Reminder < ApplicationRecord
  belongs_to :user
end
