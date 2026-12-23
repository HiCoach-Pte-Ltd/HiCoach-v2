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
  queue_with_priority AFTER_THE_OTHERS
  # With Google slow, one run can take longer than the 15 minutes to the next. Two at once would only take the other jobs' threads.
  limits_concurrency to: 1, key: ->(options = {}) { "calendar-busy-#{options[:user_id] || 'all'}" }, duration: 30.minutes, on_conflict: :discard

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
      Outage.over("google_calendar")
      CalendarEventsJob.perform_later(connection.id)
      GoogleCalendar::CalendarList.read(connection, now: now)
    rescue GoogleCalendar::Unavailable, GoogleCalendar::AccessLost => e
      Rails.logger.warn("Calendar connection #{connection.id} not brought up to date: #{e.class}: #{e.message}")
      if e.is_a?(GoogleCalendar::Unavailable)
        Outage.failed("google_calendar", e, after: 1.hour, what_it_means: "No coach's Google Calendar has been read for an hour: Google doesn't answer. " \
                                                                         "A coach can be booked over something of their own")
      end
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { calendar_not_brought_up_to_date: "CalendarConnection #{connection.id}" })
    end
  end
end
