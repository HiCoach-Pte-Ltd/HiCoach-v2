module GoogleCalendar
  # Reads the person's list of calendars again (CalendarBusyJob, every 15 minutes), so that one made, renamed or deleted at
  # Google after connecting shows that way under "Calendars that block lesson times". Raises as BusyTimes does.
  module CalendarList
    def self.read(connection, now:)
      listed = Access.new(connection, now: now).use { GoogleCalendar.client.calendars(_1) }
      connection.with_lock do
        next if connection.access_lost?

        connection.list_calendars(listed)
        connection.save!
      end
    rescue ActiveRecord::RecordNotFound
      nil # disconnected while Google was asked
    end
  end
end
