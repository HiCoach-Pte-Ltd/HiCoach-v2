# When one thing was last reminded to one person. kind names what record_id is:
#   a Reminders::Thing kind (booking, series, ... link, move): a thing waiting on an answer
#     (Reminders::Run, slice 8, piece 6); record_id is that thing's record
#   lesson_reminder, class_reminder: the student's lesson reminder (Reminders::Coming, piece 7); record_id
#     is the Lesson or the GroupClassPlace
#   briefing: the coach's daily briefing (Reminders::Briefing, piece 7); record_id is the CoachProfile
# reminded_at is the moment of the schedule last reminded for (for a lesson reminder, the moment for the
# lesson's time; for a briefing, that evening's 8 pm), updated_at when that push went. Written only by
# claim, with insert and update_all, so two runs at once can't both remind.
class Reminder < ApplicationRecord
  belongs_to :user

  # Moves one person's row on to moment, from the moment this run read (read_at), or makes it when
  # this run read none. False when another run got there first: that run sends, this one doesn't.
  def self.claim(kind:, record_id:, user_id:, read_at:, moment:, now:)
    if read_at
      where(kind: kind, record_id: record_id, user_id: user_id, reminded_at: read_at).update_all(reminded_at: moment, updated_at: now) == 1
    else
      insert({ kind: kind, record_id: record_id, user_id: user_id, reminded_at: moment, created_at: now, updated_at: now },
             unique_by: %i[kind record_id user_id]).rows.any?
    end
  end
end
