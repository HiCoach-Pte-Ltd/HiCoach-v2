# The coach's Google Calendar (spec, "Google Calendar sync", 9 Dec 2026): their calendars, the ones
# whose busy times block lesson times, when busy times were last read, and when Google stopped
# HiCoach's access (the coach then connects again).
class AddGoogleDetailsToCalendarConnections < ActiveRecord::Migration[8.1]
  def change
    add_column :calendar_connections, :calendars, :jsonb, default: [], null: false
    add_column :calendar_connections, :blocking_ids, :jsonb, default: [], null: false
    add_column :calendar_connections, :busy_read_at, :datetime
    add_column :calendar_connections, :access_lost_at, :datetime
  end
end
