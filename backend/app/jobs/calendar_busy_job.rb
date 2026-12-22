# Every 15 minutes, for every connected Google Calendar: busy times are read again
# (GoogleCalendar::BusyTimes), and the "HiCoach" calendar is brought up to date, which puts back an
# event the coach deleted or changed there (CalendarEventsJob, which alone writes, one run at a time for a
# connection). One calendar Google won't answer for doesn't stop the others.
class CalendarBusyJob < ApplicationJob
  queue_as :default

  def perform(now: Time.current)
    return unless GoogleCalendar.on?

    CalendarConnection.readable.find_each do |connection|
      GoogleCalendar::BusyTimes.new(connection, now: now).call
      CalendarEventsJob.perform_later(connection.id)
    rescue GoogleCalendar::Unavailable, GoogleCalendar::AccessLost => e
      Rails.logger.warn("Calendar connection #{connection.id} not brought up to date: #{e.class}: #{e.message}")
    end
  end
end
