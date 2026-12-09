module GoogleCalendar
  # The coach said yes on Google's page and Google sent back a code: HiCoach trades it for tokens,
  # reads the coach's calendars and their busy times. One Google account per coach (Recommended, 9
  # Dec 2026): connecting another replaces the first. The main calendar blocks lesson times to begin
  # with; connecting the same account again keeps the coach's choice.
  #
  # Returns the result the coach app shows: "connected", "not_allowed" (the coach unticked a box on
  # Google's page) or "unavailable".
  class Connect
    def initialize(user, code:, now:)
      @user = user
      @code = code
      @now = now
    end

    def call
      tokens = GoogleCalendar.client.exchange(code: @code, redirect_uri: GoogleCalendar.return_url)
      return refuse(tokens) unless (SCOPES - tokens.scopes).empty?

      calendars = GoogleCalendar.client.calendars(tokens.access_token)
      connection = save(tokens, calendars)
      begin
        BusyTimes.new(connection, now: @now).call
      rescue Unavailable => e
        Rails.logger.warn("Busy times not read on connecting: #{e.message}")
      end
      "connected"
    rescue Unavailable, AccessLost => e
      Rails.logger.warn("Google Calendar not connected: #{e.class}: #{e.message}")
      "unavailable"
    end

    private

    # Without every permission HiCoach can't do what the coach expects, so it lets go of what it got.
    def refuse(tokens)
      GoogleCalendar.client.revoke(tokens.refresh_token || tokens.access_token)
      "not_allowed"
    end

    def save(tokens, calendars)
      main = calendars.find(&:main)
      account = main&.id || "Google account"
      ids = calendars.map(&:id)
      CalendarConnection.transaction do
        others = @user.calendar_connections.where.not(google_account: account)
        @user.calendar_busy_blocks.delete_all if others.exists?
        others.destroy_all
        connection = @user.calendar_connections.find_or_initialize_by(google_account: account)
        kept = connection.persisted? && !connection.access_lost? ? connection.blocking_ids & ids : []
        connection.update!(access_token: tokens.access_token, token_expires_at: tokens.expires_at,
                           refresh_token: tokens.refresh_token || connection.refresh_token,
                           calendars: calendars.map { { "id" => _1.id, "name" => _1.name, "main" => _1.main } },
                           blocking_ids: kept.presence || [ main&.id ].compact, access_lost_at: nil)
        connection
      end
    end
  end
end
