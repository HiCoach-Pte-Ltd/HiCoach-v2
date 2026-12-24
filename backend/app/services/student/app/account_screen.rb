module Student
  module App
    # The app's Account tab (piece A9; drawing design/student/project/Account.dc.html), in the drawing's order:
    # the person's name and the email they sign in with, their children, holidays, Google Calendar and the WhatsApp number. Each row's line is
    # written here, from the services behind hicoach.app's pages. Holidays and Google Calendar name the app's own
    # screens (api_path) and keep hicoach.app's page (web_url) for older app builds. "Your card" is the app's
    # own screen (CardScreen.row; nil while payments are off), and the coach row comes from the login's sides.
    class AccountScreen
      def initialize(user, now:)
        @user = user
        @now = now
      end

      def call
        { name: @user.name, email_line: email_line, card: CardScreen.row(@user), payments: PaymentsScreen.row, children: children, holidays: holidays, google_calendar: calendar,
          whatsapp: { label: "WhatsApp number", line: WhatsappNumber.display(@user.whatsapp_number) } }
      end

      private

      # Which login this is, for someone with two. The address Apple makes for "Hide My Email" means nothing to the
      # person whose it is.
      def email_line = @user.email.end_with?(::Identity::SignInCode::APPLE_RELAY) ? "Signed in with Apple" : @user.email

      # The names on one line, "Chloe and Ethan", and each child as "Your children" lists them.
      def children
        list = Children.of(@user)
        { label: "Your children", line: list.map(&:name).to_sentence.presence, count: list.size,
          children: list.map { { id: _1.id, name: _1.name, age_line: ChildrenPage.age_line(_1, @now) } } }
      end

      # The next holiday's dates, "Sat 19 Dec – Sat 2 Jan", or "No holidays set", as hicoach.app's page says them.
      # api_path: the app's own screen reads it. shortcut: web_url stays until the app's holiday screens ship
      # (A9, 3's screens); then it goes.
      def holidays
        holiday = StudentHolidays.upcoming(@user, now: @now).first
        line = holiday ? HolidaysPage.dates(holiday.starts_on, holiday.ends_on) : HolidaysPage.new(@user, now: @now).none_line
        { label: "Holidays", line: line, api_path: "/api/v1/student/holidays", web_url: WebAddress.url(HolidaysPage::PATH.delete_prefix("/")) }
      end

      # Left out while Google Calendar is switched off on the server (GoogleCalendar.on?), since nothing can be
      # connected then, unless Apple Calendar is on, which needs no Google keys. api_path: the app's own screen
      # reads it (A9, 5). web_url stays for app builds from before it. calendar_label: the calendar connected, or nil.
      def calendar
        page = CalendarPage.new(@user)
        return unless CalendarPage.on? || page.apple_on?

        label = Copy.calendar_label(CalendarConnection.of(@user))
        { label: "Google Calendar", state: page.apple_on? ? "connected" : page.state, line: page.apple_on? ? label : page.status_line,
          calendar_label: label, api_path: "/api/v1/student/calendar", web_url: WebAddress.url(CalendarPage::PATH.delete_prefix("/")) }
      end
    end
  end
end
