# A record that shows in the coach's Google Calendar (a lesson, a group class, a student's place in
# one): once a change is saved, the coach's "HiCoach" calendar is brought up to date
# (GoogleCalendar::Events.changed). It asks nothing of the database while Google Calendar is off.
module WritesToCalendar
  extend ActiveSupport::Concern

  included do
    after_commit :write_coach_calendar
  end

  private

  def write_coach_calendar
    return unless GoogleCalendar.on?

    GoogleCalendar::Events.changed(is_a?(GroupClassPlace) ? group_class&.coach_profile_id : coach_profile_id)
  end
end
