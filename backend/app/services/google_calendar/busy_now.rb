module GoogleCalendar
  # Reads the coach's busy times again just before a student's booking is saved, another time for a
  # skipped week or a request to move a lesson is sent, and when the coach checks a time for a lesson
  # link or group class (spec, "The coach's Google Calendar": every 15 minutes, and once more at those moments), so an event the coach added a minute ago refuses the
  # booking, or shows the link form's "busy in your Google Calendar" warning. Skipped when they were read in the last
  # FRESH_FOR. If Google can't be read, the times already held are used, and the booking or link goes
  # ahead: Google being down never stops a booking, and Google being slow holds it up for WAIT at most.
  # A switched-off account's calendar isn't read (CalendarBusyJob).
  module BusyNow
    FRESH_FOR = 1.minute
    WAIT = 6.seconds

    def self.read(user, now:)
      return if !GoogleCalendar.on? || Identity::Access.refused_now?(user)

      user.calendar_connections.readable.each do |connection|
        next if connection.busy_read_at && connection.busy_read_at > now - FRESH_FOR

        GoogleCalendar.within(WAIT) { BusyTimes.new(connection, now: now).call }
      rescue Unavailable, AccessLost => e
        Rails.logger.warn("Calendar connection #{connection.id} not read before booking: #{e.class}: #{e.message}")
      end
    end
  end
end
