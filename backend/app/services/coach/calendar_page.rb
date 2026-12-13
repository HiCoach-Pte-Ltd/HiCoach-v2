module Coach
  # The coach app's Google Calendar screen (spec, "Google Calendar sync", 9 Dec 2026): whether it can
  # be connected here, the account connected, whether Google stopped HiCoach's access, the account's
  # calendars with the ones that block lesson times, and whether lessons are written into its
  # "HiCoach" calendar yet. apple: the Apple Calendar part (PhoneCalendars::Section), for this sign-in;
  # calendar_label: Schedule's label for the calendar connected, or nil.
  class CalendarPage
    def initialize(user, sign_in:)
      @user = user
      @sign_in = sign_in
    end

    def call
      connection = @user.calendar_connections.google.order(:created_at).last
      blocking = connection&.blocking_calendar_ids || []
      { available: GoogleCalendar.on?, connected: connection.present?, google_account: connection&.google_account,
        access_lost: connection&.access_lost? || false, busy_read_at: connection&.busy_read_at&.iso8601,
        lessons_written: connection&.hicoach_calendar_id.present? || false,
        calendars: (connection&.calendars || []).map do
          { id: _1["id"], name: _1["name"], main: _1["main"] == true, blocks: blocking.include?(_1["id"]) }
        end,
        calendar_label: Copy.calendar_label(CalendarConnection.of(@user)&.provider),
        apple: PhoneCalendars::Section.new(@user, sign_in: @sign_in, student: false).call }
    end
  end
end
