module Student
  module App
    # "Google Calendar" as the app shows it (piece A9, 5): hicoach.app's page (CalendarPage), every sentence
    # and label as it writes them. One of connected, connect and off is given, as the page shows one part
    # (CalendarPage#shown). result: what Google's return brought back (?calendar=), put in the page's words.
    class CalendarScreen
      def initialize(user, result:)
        @page = CalendarPage.new(user)
        @result = result
      end

      def call
        shown = @page.shown
        { title: @page.title, intro: @page.intro, available: @page.on?, state: @page.state, status_line: @page.status_line,
          google_account: @page.account, result_line: CalendarPage.result_line(@result),
          connected: (connected if shown == "connected"), connect: (connect if shown == "connect"), off: (off if shown == "off"),
          web_url: WebAddress.url(CalendarPage::PATH.delete_prefix("/")) }
      end

      private

      def connected
        { line: @page.connected_line, keep_line: @page.keep_line, apple_line: @page.apple_line,
          apple_label: @page.apple_link_label, apple_url: CalendarPage::APPLE_SYNC,
          disconnect_line: @page.disconnect_line, disconnect_label: @page.disconnect_label }
      end

      # lost_line: Google stopped HiCoach's access, shown as an alert over the button.
      def connect = { lost_line: (@page.lost_line if @page.access_lost?), button: @page.connect_label }

      # Switched off on the server: the way on is the app's own Lessons tab.
      def off = { line: @page.off_line, next_line: @page.off_next_line, next_label: @page.off_next_label }
    end
  end
end
