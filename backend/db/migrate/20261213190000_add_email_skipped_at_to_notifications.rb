# An urgent email left out because the push of the same notice reached one of the person's phones
# (slice 8, piece 11; Emails::Urgent.after_push). The admin panel's "Phone notices" says so.
class AddEmailSkippedAtToNotifications < ActiveRecord::Migration[8.1]
  def change
    add_column :notifications, :email_skipped_at, :datetime
  end
end
