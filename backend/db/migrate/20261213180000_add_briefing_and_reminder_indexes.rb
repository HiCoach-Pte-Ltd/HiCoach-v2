# The student's lesson reminder and the coach's daily briefing (slice 8, piece 7). daily_briefing is the
# coach's switch for the 8 pm briefing, on until the coach turns it off (piece 10 adds the setting). The
# two indexes keep the every-minute run cheap: it reads only the confirmed lessons and open classes that
# start in the next few days (Reminders::Coming) or tomorrow (Reminders::Briefing).
class AddBriefingAndReminderIndexes < ActiveRecord::Migration[8.1]
  def change
    add_column :coach_profiles, :daily_briefing, :boolean, default: true, null: false
    add_index :lessons, :starts_at, where: "status = 'confirmed'", name: "index_lessons_on_starts_at_confirmed"
    add_index :group_classes, :starts_at, where: "status = 'open'", name: "index_group_classes_on_starts_at_open"
  end
end
