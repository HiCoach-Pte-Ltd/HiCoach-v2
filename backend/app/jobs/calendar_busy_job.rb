# Every 15 minutes, for every connected Google Calendar: busy times are read again
# (GoogleCalendar::BusyTimes), and the "HiCoach" calendar is brought up to date, which puts back an
# event the coach deleted or changed there (CalendarEventsJob, which alone writes, one run at a time for a
# connection). One calendar Google won't answer for doesn't stop the others, nor does any other fault with one,
# which is reported.
#
# While staff have the account switched off its calendar isn't read (Joshua, 23 Dec 2026). HiCoach still
# goes to its own calendar there until the lessons that were cancelled are out of it. user_id: one person's
# calendar alone, read at once when their account is switched on again (Admin::AccountSwitches).
#
# With Google slow, a round ends after ROUND, before the next one is due. The next begins with the calendars read longest
# ago, so none is left out for good.
class CalendarBusyJob < ApplicationJob
  ROUND = 10.minutes

  queue_as :default
  queue_with_priority AFTER_THE_OTHERS
  # Two rounds at once would only take the other jobs' threads.
  limits_concurrency to: 1, key: ->(options = {}) { "calendar-busy-#{options[:user_id] || 'all'}" }, duration: 30.minutes, on_conflict: :discard

  def perform(now: Time.current, user_id: nil)
    return unless GoogleCalendar.on?

    ends_at = Time.current + ROUND
    connections = CalendarConnection.readable
    connections = connections.where(user_id: user_id) if user_id
    connections.includes(:user).order(Arel.sql("busy_read_at ASC NULLS FIRST")).each do |connection|
      break if Time.current >= ends_at

      if Identity::Access.refused_now?(connection.user)
        CalendarEventsJob.perform_later(connection.id) if connection.calendar_events.exists?
        next
      end

      GoogleCalendar.within(CalendarEventsJob::LONGEST) do
        GoogleCalendar::BusyTimes.new(connection, now: now).call
        Outage.over("google_calendar")
        CalendarEventsJob.perform_later(connection.id)
        GoogleCalendar::CalendarList.read(connection, now: now)
      end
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
