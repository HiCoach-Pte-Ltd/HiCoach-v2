module GoogleCalendar
  # The coach said yes on Google's page and Google sent back a code: HiCoach trades it for tokens,
  # reads the coach's calendars and their busy times, and writes their lessons into the "HiCoach"
  # calendar (CalendarEventsJob). One Google account per coach (Recommended, 9
  # Dec 2026): connecting another replaces the first, and so does connecting Google while Apple
  # Calendar is on (spec, "Slice 9's choices": one calendar at a time). The main calendar blocks
  # lesson times to begin with; connecting the same account again keeps the coach's choice.
  #
  # Returns the result the coach app shows: "connected" ("connected_soon" or "connected_left" when the
  # coming lessons are still in the account it replaced), "not_allowed" (the coach unticked a box on
  # Google's page) or "unavailable".
  class Connect
    # What an account whose main calendar Google doesn't name is called.
    UNNAMED = "Google account".freeze

    def initialize(user, code:, now:)
      @user = user
      @code = code
      @now = now
    end

    def call
      tokens = GoogleCalendar.client.exchange(code: @code, redirect_uri: GoogleCalendar.return_url)
      return refuse(tokens) unless (SCOPES - tokens.scopes).empty?

      calendars = GoogleCalendar.client.calendars(tokens.access_token)
      lessons = leave_other_accounts(calendars.find(&:main)&.id)
      connection = save(tokens, calendars.reject(&:hicoach), calendars.find(&:hicoach)&.id)
      begin
        BusyTimes.new(connection, now: @now).call
      rescue Unavailable => e
        Rails.logger.warn("Busy times not read on connecting: #{e.message}")
      end
      # Lessons go into the "HiCoach" calendar in the background: there may be many.
      CalendarEventsJob.perform_later(connection.id)
      lessons == "gone" ? "connected" : "connected_#{lessons}"
    rescue Unavailable, AccessLost => e
      Rails.logger.warn("Google Calendar not connected: #{e.class}: #{e.message}")
      "unavailable"
    end

    private

    # Without every permission HiCoach can't do what the coach expects, so it lets go of what it got.
    def refuse(tokens)
      GoogleCalendar.client.revoke(tokens.refresh_token || tokens.access_token) unless in_use?(tokens)
      "not_allowed"
    end

    # Whether a login is connected to this Google account: giving up the permission would end theirs too
    # (Disconnect). Without the list of calendars Google doesn't say which account it is, so it is taken for
    # the person's own.
    def in_use?(tokens)
      account = GoogleCalendar.client.calendars(tokens.access_token).find(&:main)&.id if tokens.scopes.include?(SCOPES.first)
      account ? CalendarConnection.readable.exists?(google_account: account) : @user.calendar_connections.readable.exists?
    end

    # Another Google account connected before is left as Disconnect leaves one: its lessons still to come go,
    # and so does HiCoach's access. Connecting the same account again keeps its connection. Answers as Disconnect.
    def leave_other_accounts(account)
      others = @user.calendar_connections.google.where.not(google_account: account || UNNAMED)
      Disconnect.new(@user).call(others, now: @now)
    end

    # hicoach_id: a calendar HiCoach made in this account before, used again rather than made twice.
    def save(tokens, calendars, hicoach_id)
      main = calendars.find(&:main)
      account = main&.id || UNNAMED
      ids = calendars.map(&:id)
      CalendarConnection.transaction do
        # Any other connection goes, Apple Calendar's too, and its busy times with it (the database's cascade).
        mine = @user.calendar_connections
        mine.where.not(provider: "google").or(mine.where.not(google_account: account)).destroy_all
        connection = @user.calendar_connections.find_or_initialize_by(google_account: account)
        kept = connection.persisted? && !connection.access_lost? ? connection.blocking_ids & ids : []
        connection.update!(access_token: tokens.access_token, token_expires_at: tokens.expires_at,
                           refresh_token: tokens.refresh_token || connection.refresh_token,
                           calendars: calendars.map { { "id" => _1.id, "name" => _1.name, "main" => _1.main } },
                           blocking_ids: kept.presence || [ main&.id ].compact, access_lost_at: nil,
                           hicoach_calendar_id: connection.hicoach_calendar_id || hicoach_id)
        connection
      end
    end
  end
end
