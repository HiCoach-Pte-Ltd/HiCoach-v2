# Brings one coach's "HiCoach" calendar at Google up to date (GoogleCalendar::WriteLessons): after a
# lesson or class changes, on connecting, and every 15 minutes (CalendarBusyJob). One run at a time,
# so an event is never written twice, and a minute at most for each, so that one calendar Google answers slowly for
# doesn't hold up the other coaches'. What was written by then stays, and the next run writes the rest.
class CalendarEventsJob < ApplicationJob
  LONGEST = 1.minute

  queue_as :default
  queue_with_priority AFTER_THE_OTHERS
  limits_concurrency(**ONE_AT_A_TIME)

  def perform(connection_id, now: Time.current)
    connection = CalendarConnection.readable.find_by(id: connection_id)
    return unless connection && GoogleCalendar.on?

    GoogleCalendar.within(LONGEST) { GoogleCalendar::WriteLessons.new(connection, now: now).call }
  rescue GoogleCalendar::Unavailable, GoogleCalendar::AccessLost => e
    Rails.logger.warn("Lessons not written for calendar connection #{connection_id}: #{e.class}: #{e.message}")
  end
end
