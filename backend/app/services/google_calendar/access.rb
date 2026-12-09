module GoogleCalendar
  # An access token for a connection that works now: the one held, or a new one from the refresh
  # token when it has run out (Google's last an hour). When Google no longer allows it, the
  # connection loses its access (CalendarConnection#lose_access!) and AccessLost is raised.
  class Access
    # A token this close to running out is replaced first.
    MARGIN = 1.minute

    def initialize(connection, now:)
      @connection = connection
      @now = now
    end

    def token
      expires = @connection.token_expires_at
      return @connection.access_token if @connection.access_token.present? && expires && expires > @now + MARGIN
      raise AccessLost, "no refresh token" if @connection.refresh_token.blank?

      tokens = GoogleCalendar.client.refresh(@connection.refresh_token)
      @connection.update!(access_token: tokens.access_token, token_expires_at: tokens.expires_at,
                          refresh_token: tokens.refresh_token || @connection.refresh_token)
      tokens.access_token
    rescue AccessLost
      @connection.lose_access!(@now) unless @connection.access_lost?
      raise
    end
  end
end
