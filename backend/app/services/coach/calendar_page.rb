module Coach
  # The coach app's Google Calendar screen (spec, "Google Calendar sync", 9 Dec 2026): whether it can
  # be connected here, the account connected, whether Google stopped HiCoach's access, and the
  # account's calendars with the ones that block lesson times.
  class CalendarPage
    def initialize(user)
      @user = user
    end

    def call
      connection = @user.calendar_connections.order(:created_at).last
      blocking = connection&.blocking_calendar_ids || []
      { available: GoogleCalendar.on?, connected: connection.present?, google_account: connection&.google_account,
        access_lost: connection&.access_lost? || false, busy_read_at: connection&.busy_read_at&.iso8601,
        calendars: (connection&.calendars || []).map do
          { id: _1["id"], name: _1["name"], main: _1["main"] == true, blocks: blocking.include?(_1["id"]) }
        end }
    end
  end
end
