# Every 15 minutes, for every connected Google Calendar: busy times are read again
# (GoogleCalendar::BusyTimes), and the "HiCoach" calendar is brought up to date, which puts back an
# event the coach deleted or changed there (CalendarEventsJob, which alone writes, one run at a time for a
# connection). One calendar Google won't answer for doesn't stop the others, nor does any other fault with one,
# which is reported.
#
# While staff have the account switched off its calendar isn't read (Joshua, 23 Dec 2026). HiCoach still
# goes to its own calendar there until the lessons that were cancelled are out of it. user_id: one person's
# calendar alone, read at once when their account is switched on again (Admin::AccountSwitches).
class CalendarBusyJob < ApplicationJob
  queue_as :default

  def perform(now: Time.current, user_id: nil)
    return unless GoogleCalendar.on?

    connections = CalendarConnection.readable
    connections = connections.where(user_id: user_id) if user_id
    connections.includes(:user).find_each do |connection|
      if Identity::Access.refused_now?(connection.user)
        CalendarEventsJob.perform_later(connection.id) if connection.calendar_events.exists?
        next
      end

      GoogleCalendar::BusyTimes.new(connection, now: now).call
      CalendarEventsJob.perform_later(connection.id)
    rescue GoogleCalendar::Unavailable, GoogleCalendar::AccessLost => e
      Rails.logger.warn("Calendar connection #{connection.id} not brought up to date: #{e.class}: #{e.message}")
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { calendar_not_brought_up_to_date: "CalendarConnection #{connection.id}" })
    end
  end
end
