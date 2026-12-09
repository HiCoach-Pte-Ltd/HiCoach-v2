# Until when the coach has snoozed the alarm-style pop-up for requests waiting on their answer (spec,
# "Notifications": "Snooze hides it for 30 minutes"). On the coach, so it holds on every device.
class AddRequestsSnoozedUntilToCoachProfiles < ActiveRecord::Migration[8.1]
  def change
    add_column :coach_profiles, :requests_snoozed_until, :datetime
  end
end
