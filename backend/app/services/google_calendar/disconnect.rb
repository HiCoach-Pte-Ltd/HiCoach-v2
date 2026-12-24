module GoogleCalendar
  # The coach disconnects: their lessons still to come leave the "HiCoach" calendar, HiCoach gives up
  # its access at Google (when Google answers; the access is forgotten here either way) and its busy
  # times stop blocking lesson times (they go with the connection). Apple Calendar on an iPhone is
  # left as it is (PhoneCalendars).
  #
  # The person waits for this, and the app gives up on an answer after 15 seconds, so the lessons go AT_ONCE
  # at a time and Google has TO_CLEAR and then TO_REVOKE seconds at most. Lessons it hasn't taken away by then
  # stay there, as when it is down (Connect). HiCoach keeps no access to try again with (docs/data-retention.md),
  # so the person is told (Student::CalendarPage::DISCONNECTED).
  #
  # Two logins can share one Google account, and Google keeps one permission for both: it is given up only when
  # the last of them leaves. An account is known by its main calendar's id, its address (google_account).
  class Disconnect
    AT_ONCE = 4
    TO_CLEAR = 8
    TO_REVOKE = 4

    def initialize(user)
      @user = user
    end

    # Where the lessons still to come are: "gone", "soon" (still at Google, but another login on the account
    # takes them away at its next run) or "left".
    def call(connections = @user.calendar_connections.google, now: Time.current)
      said = connections.to_a.map { leave(_1, now) }
      %w[left soon].find { said.include?(_1) } || "gone"
    end

    private

    # One connection of the person's; answers as call. The connection goes before the lessons do, so that a run writing
    # lessons at that moment stops at its next one (WriteLessons) and leaves none behind.
    def leave(connection, now)
      gone, token, last = GoogleCalendar.within(TO_CLEAR) do
        access_token = token_now(connection, now)
        token = connection.refresh_token.presence || connection.access_token.presence
        to_come, last = forget(connection, now)
        [ take_away(access_token, connection.hicoach_calendar_id, to_come), token, last ]
      end
      begin
        GoogleCalendar.within(TO_REVOKE) { GoogleCalendar.client.revoke(token) } if last && token && GoogleCalendar.on?
      rescue Unavailable, AccessLost => e
        Rails.logger.warn("Google access not given up at Google: #{e.message}")
      end
      return "gone" if gone

      cleared_by_another?(connection) ? "soon" : "left"
    end

    # A token to take the lessons away with; nil with none to take, or when Google gives none.
    def token_now(connection, now)
      return if to_come(connection, now).empty? || !GoogleCalendar.on? || connection.access_lost?

      Access.new(connection, now: now, tell: false).token
    rescue Unavailable, AccessLost => e
      Rails.logger.warn("Lessons not taken out of Google Calendar on disconnecting: #{e.message}")
      nil
    end

    # Google's ids of the lessons still to come that are in the calendar.
    def to_come(connection, now)
      CalendarEvent.where(calendar_connection_id: connection.id).select { _1.written != WriteLessons::DELETED && (_1.starts_at || now) > now }
                   .map(&:google_event_id)
    end

    # Deletes the connection. Returns the lessons still to come that were in the calendar then, and whether no other
    # login still uses its Google account. Every connection of the account is held meanwhile, so of two leaving at once
    # the second finds the first gone.
    def forget(connection, now)
      CalendarConnection.transaction do
        same = CalendarConnection.google.where(google_account: connection.google_account).order(:id).lock.to_a
        connection.hicoach_calendar_id = same.find { _1 == connection }&.hicoach_calendar_id
        lessons = to_come(connection, now)
        connection.destroy!
        # Accounts without a name may not be the same one.
        [ lessons, connection.google_account == Connect::UNNAMED || (same - [ connection ]).none?(&:readable?) ]
      end
    end

    # WriteLessons takes away what isn't its own once it is alone in the calendar (strays).
    def cleared_by_another?(connection)
      others = CalendarConnection.google.where(hicoach_calendar_id: connection.hicoach_calendar_id).to_a
      connection.hicoach_calendar_id.present? && others.one? && others.first.readable?
    end

    # Whether none of the lessons is left in the calendar.
    def take_away(access_token, calendar_id, ids)
      return ids.empty? if ids.empty? || access_token.nil?

      delete(access_token, calendar_id, ids)
      true
    rescue Unavailable, AccessLost => e
      Rails.logger.warn("Lessons not taken out of Google Calendar on disconnecting: #{e.message}")
      false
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
