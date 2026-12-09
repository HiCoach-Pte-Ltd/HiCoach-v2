# Reminder emails (spec, "Notifications", 9 Dec 2026): when a person stopped them with the link at
# the foot of one, and when a notification was also sent by email.
class AddReminderEmails < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :reminder_emails_stopped_at, :datetime
    add_column :notifications, :emailed_at, :datetime
  end
end
