module GoogleCalendar
  # An access token for a connection that works now: the one held, or a new one from the refresh
  # token when it has run out (Google's last an hour). When Google no longer allows it, the
  # connection loses its access (CalendarConnection#lose_access!), the person is told once
  # (calendar_access_lost), and AccessLost is raised. tell: false when they are disconnecting it themself.
  class Access
    # A token this close to running out is replaced first.
    MARGIN = 1.minute

    def initialize(connection, now:, tell: true)
      @connection = connection
      @now = now
      @tell = tell
    end

    # Yields the token for questions to Google. Access can end while the token held still has time on it:
    # Google then refuses the token itself, so it is asked for another, which says whether access is lost.
    def use
      held = token
      begin
        yield held
      rescue AccessLost
        @connection.update!(token_expires_at: nil)
        token
        raise Unavailable, "Google refused a token it gave; it has given another"
      end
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
      # Together, so a notice that couldn't be saved is tried again by the next reading.
      CalendarConnection.transaction { tell if @connection.lose_access!(@now) && @tell }
      raise
    end

    private

    def tell
      user = @connection.user
      Notify.record(user: user, kind: "calendar_access_lost", data: { to_coach: user.coach_profile.present? })
    end
  end
end
