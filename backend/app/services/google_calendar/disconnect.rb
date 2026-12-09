module GoogleCalendar
  # The coach disconnects: HiCoach gives up its access at Google (when Google answers; the access is
  # forgotten here either way) and its busy times stop blocking lesson times.
  class Disconnect
    def initialize(user)
      @user = user
    end

    def call
      @user.calendar_connections.to_a.each do |connection|
        token = connection.refresh_token.presence || connection.access_token.presence
        begin
          GoogleCalendar.client.revoke(token) if token && GoogleCalendar.on?
        rescue Unavailable, AccessLost => e
          Rails.logger.warn("Google access not given up at Google: #{e.message}")
        end
        connection.destroy!
      end
      @user.calendar_busy_blocks.delete_all
    end
  end
end
