module GoogleCalendar
  # The coach disconnects: their lessons still to come leave the "HiCoach" calendar, HiCoach gives up
  # its access at Google (when Google answers; the access is forgotten here either way) and its busy
  # times stop blocking lesson times (they go with the connection). Apple Calendar on an iPhone is
  # left as it is (PhoneCalendars).
  #
  # The person waits for this, and the app gives up on an answer after 15 seconds, so the lessons go AT_ONCE
  # at a time and Google has TO_CLEAR and then TO_REVOKE seconds at most. Lessons it hasn't taken away by then
  # stay there, as when it is down (Connect).
  class Disconnect
    AT_ONCE = 4
    TO_CLEAR = 8
    TO_REVOKE = 4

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
        GoogleCalendar.within(TO_REVOKE) { GoogleCalendar.client.revoke(token) } if token && GoogleCalendar.on?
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

      GoogleCalendar.within(TO_CLEAR) do
        token = Access.new(connection, now: now, tell: false).token
        delete(token, connection.hicoach_calendar_id, to_come.map(&:google_event_id))
      end
    rescue Unavailable, AccessLost, CalendarGone => e
      Rails.logger.warn("Lessons not taken out of Google Calendar on disconnecting: #{e.message}")
    end

    # Google can refuse a few for asking too fast: they are asked again while the others get through.
    def delete(token, calendar_id, ids)
      while ids.any?
        left = still_left(token, calendar_id, ids)
        raise Unavailable, "#{left.size} not taken away" if left.size == ids.size

        ids = left
        sleep 1 if ids.any?
      end
    end

    # The ones Google didn't take away. Each thread stops at its first failure. They ask nothing of the database.
    def still_left(token, calendar_id, ids)
      waiting = Queue.new(ids).close
      failed = Queue.new
      seconds = GoogleCalendar.seconds_left
      Array.new([ AT_ONCE, ids.size ].min) do
        Thread.new do
          GoogleCalendar.within(seconds) do
            while (id = waiting.pop)
              GoogleCalendar.client.delete_event(token, calendar_id, id)
            end
          rescue Unavailable, AccessLost
            failed << id
          end
        end
      end.each(&:join)
      Array.new(failed.size) { failed.pop } + Array.new(waiting.size) { waiting.pop }
    end
  end
end
