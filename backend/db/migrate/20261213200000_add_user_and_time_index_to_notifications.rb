# The list of notices (slice 8, piece 12) reads a person's notices of the last 90 days, newest first.
class AddUserAndTimeIndexToNotifications < ActiveRecord::Migration[8.1]
  def change
    add_index :notifications, %i[user_id created_at]
  end
end
