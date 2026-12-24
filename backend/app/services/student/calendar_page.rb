module Student
  # "Google Calendar", hicoach.app/account/calendar (Joshua, 10 Dec 2026): a student or parent
  # connects their Google Calendar. Their lessons then go into a calendar called HiCoach there
  # (GoogleCalendar::StudentEvents), and the booking page marks the times they're busy. Connecting is
  # optional; it is offered once more after their first booking (OFFER). Every sentence is here.
  # With Apple Calendar on, on their iPhone (PhoneCalendars), the page says so and can turn it off
  # (spec, slice 9's choice 16).
  class CalendarPage
    PATH = "/account/calendar".freeze
    CONNECT_PATH = "#{PATH}/connect".freeze
    DISCONNECT_PATH = "#{PATH}/disconnect".freeze
    TURN_OFF_PATH = "#{PATH}/turn_off".freeze
    APPLE_SYNC = "https://calendar.google.com/calendar/syncselect".freeze
    # After disconnecting, by where the coming lessons are (GoogleCalendar::Disconnect#call).
    DISCONNECTED = {
      "gone" => "Google Calendar disconnected.",
      "soon" => "Google Calendar disconnected. Your coming lessons are still in it for now. HiCoach takes them out once Google answers.",
      "left" => "Google Calendar disconnected, but your coming lessons may still be in it. To remove them, delete the calendar " \
                "called HiCoach in Google Calendar, or connect again later and then disconnect."
    }.freeze

    # What happened on Google's page, as Google sends the student back (?calendar=).
    RESULTS = {
      "connected" => "Google Calendar connected. Your lessons appear in it within a minute.",
      "connected_soon" => "Google Calendar connected. Your coming lessons are also still in the Google account you used before. " \
                          "HiCoach takes them out once Google answers.",
      "connected_left" => "Google Calendar connected, but your coming lessons may still be in the Google account you used before too. " \
                          "To remove them, delete the calendar called HiCoach in that account's Google Calendar.",
      "cancelled" => "Nothing was connected. You can connect any time.",
      "not_allowed" => "HiCoach needs every box ticked on Google's page. Connect again and leave them all ticked.",
      "expired" => "That took too long. Connect again.",
      "other_login" => "That was started from a different sign-in, so nothing was connected. Connect again here.",
      "unavailable" => "Google didn't answer just now. Try again in a minute."
    }.freeze

    # The card on the lesson page (or home) after a student's first booking.
    OFFER_TITLE = "Add your lessons to Google Calendar".freeze
    OFFER_LINE = "Your lessons go into a calendar called HiCoach, and the booking page shows when you're busy.".freeze

    OFFER_BUTTON = "Connect Google Calendar".freeze
    # The iPhone's card (spec, slice 9's choice 15): the app asks the phone for a calendar instead of Google.
    OFFER_IPHONE = { title: "Add your lessons to your calendar", line: OFFER_LINE, button_label: "Choose a calendar" }.freeze

    def self.on? = GoogleCalendar.on?

    # hicoach.app's card after this booking: the first one, while they have none connected, and Google is on.
    def self.offer?(user, made) = on? && first_booking?(user, made)

    # The student's first booking while they have no calendar connected (Google or iPhone).
    def self.first_booking?(user, made)
      return false unless user.calendar_connections.none?

      ids = made.map(&:id)
      Lesson.where(payer: user).where.not(id: ids).none? && RecurringSeries.where(payer: user).where.not(id: ids).none?
    end

    # The app's card after a first booking, or nil: Google's words (null while Google is off) and the iPhone's.
    # The app shows the card when google is true, or on an iPhone.
    def self.app_offer(user, made)
      return unless first_booking?(user, made)

      google = on?
      { google: google, title: (OFFER_TITLE if google), line: (OFFER_LINE if google), button_label: (OFFER_BUTTON if google),
        iphone: OFFER_IPHONE }
    end

    def self.result_line(result) = RESULTS[result.to_s]

    def initialize(user)
      @user = user
      @connection = user.calendar_connections.google.order(:created_at).last
      @phone = user.calendar_connections.iphone.order(:created_at).last
    end

    def on? = self.class.on?
    def connected? = @connection.present? && !@connection.access_lost?
    def access_lost? = @connection&.access_lost? || false
    def account = @connection&.google_account
    # Apple Calendar is on, on one of the person's iPhones.
    def apple_on? = @phone.present?

    def intro
      "Your lessons go into a calendar called HiCoach in your Google Calendar, and your coach's booking page " \
        "shows the times you're busy. HiCoach sees only when you're busy, never what your events are."
    end

    # The short line beside "Google Calendar" on the app's Account tab, with its state: "apple" with
    # Apple Calendar on and no Google Calendar.
    def state = (connected? && "connected") || (apple_on? && "apple") || (access_lost? && "access_lost") || "not_connected"

    # Which part the page shows: the connected account with Disconnect (also while connecting is
    # switched off, so it can still be disconnected), Apple Calendar on with Turn off, the
    # switched-off lines, or the connect button.
    def shown = (connected? && "connected") || (apple_on? && "apple") || google_shown

    # Google's part alone, as the app shows it beside its own Apple Calendar part.
    def google_shown = (connected? && "connected") || (on? ? "connect" : "off")

    def status_line
      { "connected" => "Connected to #{account}", "apple" => "Apple Calendar on", "access_lost" => "Access lost. Connect again" }
        .fetch(state, "Not connected")
    end

    def off_line = "Connecting Google Calendar isn't available yet"
    # Switched off, the page still leads somewhere: the lessons, where each one's day and time are.
    def off_next_line = "Until then, your lessons and their times are under Lessons."
    def off_next_label = "See your lessons"
    def off_next_path = "/lessons"

    # The web page's heading and the line under it: Apple Calendar's while it is on, else Google's. The page is
    # read in a browser, so its lines say "your iPhone" where the app's say "this iPhone".
    WEB_APPLE_LINE = "Your lessons go into a calendar called HiCoach in Apple's Calendar app on your iPhone, and your " \
                     "coach's booking page shows the times you're busy. Only when you're busy leaves your iPhone, never what " \
                     "your events are.".freeze
    WEB_STUDENT_OFF_LINE = "Your coming lessons leave Apple Calendar on your iPhone, and your coach's booking page stops " \
                           "showing when you're busy.".freeze
    WEB_COACH_OFF_LINE = "Your coming lessons leave Apple Calendar on your iPhone, and times you're busy stop blocking " \
                         "lesson times.".freeze
    def heading = shown == "apple" ? PhoneCalendars::Section::TITLE : title
    def heading_line = shown == "apple" ? WEB_APPLE_LINE : intro
    # What turning Apple Calendar off does (a coach's words for a login that coaches).
    # A browser can't see what is in the calendar on the iPhone, so it always says what else goes.
    def turn_off_line = "#{@user.coach_profile ? WEB_COACH_OFF_LINE : WEB_STUDENT_OFF_LINE} #{PhoneCalendars::Section::OWN_EVENTS_LINE}"

    # The page's labels.
    def title = "Google Calendar"
    def connect_label = OFFER_BUTTON
    def disconnect_label = "Disconnect"
    def apple_link_label = "Open Google's page"
    def connected_line = "Connected to #{account}."
    def lost_line = "Google stopped HiCoach's access to your calendar. Connect again to keep your lessons in it."
    def keep_line = "Deleting a lesson in Google Calendar doesn't cancel it, and HiCoach won't put it back. Move or cancel lessons here in HiCoach."
    def apple_line = "Using Apple's Calendar app on an iPhone? Switch the HiCoach calendar on once, on Google's page."
    def disconnect_line = "Disconnecting takes your coming lessons out of Google Calendar."
    # "Apple Calendar is on, on your iPhone. Your lessons go into it while the HiCoach app is open there."
    def iphone_title = "Apple Calendar is on, on your iPhone."
    def iphone_line = "Your lessons go into it while the HiCoach app is open there."
    def turn_off_label = "Turn off"
  end
end
