module PhoneCalendars
  # The "Apple Calendar" part of the app's calendar screens, the coach's (Coach::CalendarPage) and the
  # student's (Student::App::CalendarScreen): whether it is on, on this iPhone or another, when busy
  # times were last sent, and every sentence and label the part shows, so the app writes none of its
  # own (spec, slice 9's choices 3, 8, 10, 11 and 13). "This iPhone" is the sign-in asking: an iPhone's
  # connection belongs to the sign-in it was turned on in.
  class Section
    TITLE = "Apple Calendar".freeze
    COACH_LINE = "Your lessons and group classes go into a calendar called HiCoach in Apple's Calendar app on this iPhone, " \
                 "and times you're busy can't be booked. Only when you're busy leaves your iPhone, never what your events are.".freeze
    STUDENT_LINE = "Your lessons go into a calendar called HiCoach in Apple's Calendar app on this iPhone, and your coach's " \
                   "booking page shows the times you're busy. Only when you're busy leaves your iPhone, never what your events are.".freeze
    CHANGES_LINE = "Changes reach Apple Calendar while HiCoach is open on this iPhone.".freeze
    USE_LABEL = "Use Apple Calendar".freeze
    # The Settings or Account row's name on an iPhone; elsewhere it stays "Google Calendar".
    ROW_LABEL = "Calendar".freeze
    # Over the coach's ticks of the iPhone's calendars (spec, slice 9's choice 7); a student has none.
    BLOCKS_LABEL = "Calendars that block lesson times".freeze
    TURNED_OFF = "Apple Calendar turned off.".freeze
    COACH_OFF_LINE = "Your coming lessons leave Apple Calendar on this iPhone, and times you're busy stop blocking lesson times.".freeze
    STUDENT_OFF_LINE = "Your coming lessons leave Apple Calendar on this iPhone, and your coach's booking page stops showing when you're busy.".freeze
    # Said before the HiCoach calendar goes from the iPhone, when it holds events the person added (or it can't be told).
    OWN_EVENTS_LINE = "Any events you added to the HiCoach calendar yourself are deleted too.".freeze
    OTHER_IPHONE_LINE = "Using this iPhone turns Apple Calendar off on your other iPhone, and the HiCoach calendar leaves it.".freeze
    GOOGLE_INSTEAD = "Apple Calendar is on. Connecting Google Calendar turns it off, and your coming lessons leave Apple Calendar on your iPhone.".freeze

    # server_time: the iPhone counts from it, not from its own clock, which someone can have set by hand.
    # sign_in: this request's AllowlistedJwt (nil when it ended meanwhile). student: the student's words.
    def initialize(user, sign_in:, student:)
      @user = user
      @sign_in = sign_in
      @student = student
    end

    def call
      connection = @user.calendar_connections.iphone.order(:created_at).last
      here = connection.present? && @sign_in.present? && connection.allowlisted_jwt_id == @sign_in.id
      { title: TITLE, line: @student ? STUDENT_LINE : COACH_LINE, changes_line: CHANGES_LINE, use_label: USE_LABEL,
        row_label: ROW_LABEL, blocks_label: (BLOCKS_LABEL unless @student), own_events_line: OWN_EVENTS_LINE,
        server_time: Time.current.iso8601, on: connection.present?, on_this_iphone: here, busy_read_at: connection&.busy_read_at&.iso8601,
        busy_line: (busy_line(connection.busy_read_at) if connection&.busy_read_at),
        other_iphone: (other_iphone if connection && !here),
        replace_google: { title: "Use Apple Calendar instead?", line: GOOGLE_ON, confirm_label: USE_LABEL, keep_label: "Keep Google Calendar" },
        replace_apple: { title: "Use Google Calendar instead?", line: GOOGLE_INSTEAD, confirm_label: "Use Google Calendar",
                         keep_label: "Keep Apple Calendar" },
        turn_off: { title: "Turn off Apple Calendar?", line: @student ? STUDENT_OFF_LINE : COACH_OFF_LINE, confirm_label: "Turn off",
                    keep_label: "Keep it", done_line: TURNED_OFF },
        permission: { refused_line: "HiCoach isn't allowed to use your calendars. Allow it in Settings, then come back.",
                      settings_label: "Open Settings",
                      add_only_line: "HiCoach can add your lessons but can't see when you're busy. To block those times, allow Full Access in Settings." } }
    end

    private

    # replace: the sheet before it leaves the other iPhone. This one can't look into that calendar, so the app
    # always adds own_events_line.
    def other_iphone
      { line: OTHER_IPHONE, button: "Use this iPhone",
        replace: { title: "Use this iPhone instead?", line: OTHER_IPHONE_LINE, confirm_label: "Use this iPhone",
                   keep_label: "Keep the other iPhone" } }
    end

    def busy_line(at) = "Busy times last sent from your iPhone on #{Copy.day(at)}, #{Copy.time(at)}."
  end
end
