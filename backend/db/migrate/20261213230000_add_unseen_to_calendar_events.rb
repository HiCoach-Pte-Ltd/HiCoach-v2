# What the iPhone's HiCoach calendar holds (slice 9, piece 2; PhoneCalendars.sync). An event HiCoach has
# told the phone to write but hasn't seen there yet is unseen: the next sync writes it again, with no
# notice and without counting as a student's deletion, so a phone that failed half-way never tells a
# coach they deleted something. Google's events are never unseen.
class AddUnseenToCalendarEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :calendar_events, :unseen, :boolean, null: false, default: false
  end
end
