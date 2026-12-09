# Every 15 minutes: the busy times of every connected Google Calendar are read again
# (GoogleCalendar::BusyTimes). One calendar Google won't answer for doesn't stop the others.
class CalendarBusyJob < ApplicationJob
  queue_as :default

  def perform(now: Time.current)
    return unless GoogleCalendar.on?

    CalendarConnection.readable.find_each do |connection|
      GoogleCalendar::BusyTimes.new(connection, now: now).call
    rescue GoogleCalendar::Unavailable, GoogleCalendar::AccessLost => e
      Rails.logger.warn("Busy times not read for calendar connection #{connection.id}: #{e.class}: #{e.message}")
    end
  end
end
