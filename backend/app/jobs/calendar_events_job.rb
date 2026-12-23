# Brings one coach's "HiCoach" calendar at Google up to date (GoogleCalendar::WriteLessons): after a
# lesson or class changes, on connecting, and every 15 minutes (CalendarBusyJob). One run at a time
# for a connection, so an event is never written twice.
class CalendarEventsJob < ApplicationJob
  queue_as :default
  queue_with_priority AFTER_THE_OTHERS
  limits_concurrency to: 1, key: ->(connection_id, *) { "calendar-events-#{connection_id}" }, duration: 10.minutes

  def perform(connection_id, now: Time.current)
    connection = CalendarConnection.readable.find_by(id: connection_id)
    return unless connection && GoogleCalendar.on?

    GoogleCalendar::WriteLessons.new(connection, now: now).call
  rescue GoogleCalendar::Unavailable, GoogleCalendar::AccessLost => e
    Rails.logger.warn("Lessons not written for calendar connection #{connection_id}: #{e.class}: #{e.message}")
  end
end
