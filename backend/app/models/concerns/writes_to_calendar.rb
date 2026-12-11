# A record that shows in the coach's Google Calendar (a lesson, a group class, a student's place in
# one): once a change is saved, the "HiCoach" calendars of the coach and of the students who pay for
# it are brought up to date (GoogleCalendar::Events.changed). It asks nothing of the database while Google Calendar is off.
module WritesToCalendar
  extend ActiveSupport::Concern

  included do
    after_commit :write_coach_calendar
  end

  private

  def write_coach_calendar
    return unless GoogleCalendar.on?

    coach_id = is_a?(GroupClassPlace) ? group_class&.coach_profile_id : coach_profile_id
    students = case self
    when GroupClass then places.pluck(:payer_id)
    else [ payer_id ]
    end
    GoogleCalendar::Events.changed(coach_id, students.compact)
  end
end
