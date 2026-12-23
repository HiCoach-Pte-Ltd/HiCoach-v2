module GoogleCalendar
  # The coach disconnects: their lessons still to come leave the "HiCoach" calendar, HiCoach gives up
  # its access at Google (when Google answers; the access is forgotten here either way) and its busy
  # times stop blocking lesson times (they go with the connection). Apple Calendar on an iPhone is
  # left as it is (PhoneCalendars).
  class Disconnect
    def initialize(user)
      @user = user
    end

    def call(now: Time.current)
      @user.calendar_connections.google.to_a.each { leave(_1, now) }
    end

    # One connection of the person's.
    def leave(connection, now)
      take_lessons_away(connection, now)
      token = connection.refresh_token.presence || connection.access_token.presence
      begin
        GoogleCalendar.client.revoke(token) if token && GoogleCalendar.on?
      rescue Unavailable, AccessLost => e
        Rails.logger.warn("Google access not given up at Google: #{e.message}")
      end
      connection.destroy!
    end

    private

    def take_lessons_away(connection, now)
      return unless GoogleCalendar.on? && connection.hicoach_calendar_id.present? && !connection.access_lost?

      to_come = connection.calendar_events.select { (_1.starts_at || now) > now }
      return if to_come.empty?

      token = Access.new(connection, now: now, tell: false).token
      to_come.each { GoogleCalendar.client.delete_event(token, connection.hicoach_calendar_id, _1.google_event_id) }
    rescue Unavailable, AccessLost, CalendarGone => e
      Rails.logger.warn("Lessons not taken out of Google Calendar on disconnecting: #{e.message}")
    end
  end
end
