require "test_helper"

# The words for an iPhone's calendar on the screens (slice 9, piece 3; spec, "Slice 9's choices" 11, 12
# and 16): the app's calendar screens with their Apple Calendar part, "this iPhone" or another, the
# labels on Schedule and the Account row, the booking page's line and the lesson link's warning, and
# hicoach.app's calendar page with Apple Calendar on. Sat 12 Dec 2026, 8:45 am. Daniel and Lisa start
# with the sample Google connections; Google's keys are not set unless a test says so.
class CalendarWordsIntegrationTest < ActionDispatch::IntegrationTest
  PHONE = "iphone-7f3c2a91-made-up".freeze
  PAGE = "/account/calendar".freeze

  setup { CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000) }

  def now = t("2026-12-12 08:45")
  def at_sample_time(&) = travel_to(now, &)
  def body = response.parsed_body

  # Marcus, who has no calendar, has no sample password.
  def marcus
    users(:marcus).update!(password: "correct-horse") if users(:marcus).encrypted_password.blank?
    bearer(sign_in(:marcus))
  end

  # A token for the person, with Apple Calendar turned on in that sign-in, in place of their Google Calendar.
  def on_iphone(name, phone_id: PHONE)
    token = sign_in(name)
    put "/api/v1/calendar/phone", params: { phone_id: phone_id, replace: true }, headers: bearer(token), as: :json
    assert_response :ok
    token
  end

  def send_busy(token, from, to)
    at_sample_time do
      put "/api/v1/calendar/phone/busy", params: { phone_id: PHONE, spans: [ { starts_at: t(from).iso8601, ends_at: t(to).iso8601 } ] },
                                         headers: bearer(token), as: :json
    end
    assert_response :ok
  end

  def web_sign_in(user, return_to: PAGE)
    post "/auth/password", params: { email: user.email, password: "correct-horse", return_to: return_to }
    assert_redirected_to return_to
  end

  test "the coach's calendar screen: Apple Calendar on this iPhone, with when busy times were last sent" do
    token = on_iphone(:daniel)
    send_busy(token, "2026-12-15 19:00", "2026-12-15 20:00")

    travel_to(now) { get "/api/v1/coach/calendar", headers: bearer(token) }
    assert_response :ok
    apple = body["apple"]
    assert_equal now.iso8601, apple["server_time"]
    assert_equal [ "Apple Calendar connected", false ], [ body["calendar_label"], body["connected"] ]
    assert_equal [ "Apple Calendar", true, true, now.iso8601, nil ], apple.values_at("title", "on", "on_this_iphone", "busy_read_at", "other_iphone")
    assert_equal "Your lessons and group classes go into a calendar called HiCoach in Apple's Calendar app on this iPhone, and times " \
                 "you're busy can't be booked. Only when you're busy leaves your iPhone, never what your events are.", apple["line"]
    assert_equal "Changes reach Apple Calendar while HiCoach is open on this iPhone.", apple["changes_line"]
    assert_equal "Busy times last sent from your iPhone on Sat 12 Dec, 8:45 am.", apple["busy_line"]
    assert_equal [ "Use Apple Calendar", "Calendar", "Calendars that block lesson times" ], apple.values_at("use_label", "row_label", "blocks_label")
    assert_equal({ "title" => "Turn off Apple Calendar?",
                   "line" => "Your coming lessons leave Apple Calendar on this iPhone, and times you're busy stop blocking lesson times.",
                   "confirm_label" => "Turn off", "keep_label" => "Keep it", "done_line" => "Apple Calendar turned off." }, apple["turn_off"])
    assert_equal({ "title" => "Use Apple Calendar instead?",
                   "line" => "Google Calendar is connected. Using Apple Calendar disconnects it, and your coming lessons leave Google Calendar.",
                   "confirm_label" => "Use Apple Calendar", "keep_label" => "Keep Google Calendar" }, apple["replace_google"])
    assert_equal({ "title" => "Use Google Calendar instead?",
                   "line" => "Apple Calendar is on. Connecting Google Calendar turns it off, and your coming lessons leave Apple Calendar on your iPhone.",
                   "confirm_label" => "Use Google Calendar", "keep_label" => "Keep Apple Calendar" }, apple["replace_apple"])
    assert_equal({ "refused_line" => "HiCoach isn't allowed to use your calendars. Allow it in Settings, then come back.",
                   "settings_label" => "Open Settings",
                   "add_only_line" => "HiCoach can add your lessons but can't see when you're busy. To block those times, allow Full Access in Settings." },
                 apple["permission"])
  end

  test "the coach's calendar screen from another sign-in: on another iPhone, with Use this iPhone" do
    on_iphone(:daniel)
    get "/api/v1/coach/calendar", headers: auth(:daniel)
    assert_equal [ true, false, nil, nil ], body["apple"].values_at("on", "on_this_iphone", "busy_read_at", "busy_line")
    assert_equal({ "line" => "Apple Calendar is on, on another iPhone.", "button" => "Use this iPhone",
                   "replace" => { "title" => "Use this iPhone instead?",
                                  "line" => "Using this iPhone turns Apple Calendar off on your other iPhone, and the HiCoach calendar leaves it.",
                                  "confirm_label" => "Use this iPhone", "keep_label" => "Keep the other iPhone" } }, body["apple"]["other_iphone"])
  end

  test "closing an account with Apple Calendar on says the person's own events go too, in the app and on hicoach.app; without it, nothing" do
    line = "Any events you added to the HiCoach calendar yourself are deleted too."
    { daniel: "coach", marcus: "student" }.each do |name, side|
      marcus
      path = "/api/v1/#{side}/account_closure"
      get path, headers: auth(name)
      assert_nil body.fetch("own_events"), "#{name}: no Apple Calendar"
      assert_not_includes body["does"]["lines"], line

      token = on_iphone(name)
      get path, headers: bearer(token)
      assert_equal({ "line" => line, "on_this_iphone" => true }, body["own_events"])
      get path, headers: auth(name)
      assert_equal({ "line" => line, "on_this_iphone" => false }, body["own_events"])
    end

    web_sign_in(users(:marcus), return_to: "/account")
    get "/account/close"
    assert_select "section[aria-labelledby=close-does] p", text: line, count: 1
    users(:marcus).calendar_connections.destroy_all
    get "/account/close"
    assert_select "p", text: line, count: 0
  end

  test "the coach's calendar screen with Google Calendar or nothing: Apple Calendar is off, and the label follows" do
    get "/api/v1/coach/calendar", headers: auth(:daniel)
    assert_equal [ "Google Calendar connected", false, false, nil ], [ body["calendar_label"], *body["apple"].values_at("on", "on_this_iphone", "other_iphone") ]
    get "/api/v1/coach/calendar", headers: auth(:new_coach)
    assert_equal [ nil, false ], [ body["calendar_label"], body.dig("apple", "on") ]
  end

  test "Schedule's label names the calendar connected" do
    params = { from: "2026-12-14", to: "2026-12-20" }
    at_sample_time { get "/api/v1/coach/schedule", params: params, headers: auth(:daniel) }
    assert_equal [ true, "Google Calendar connected" ], body.values_at("calendar_connected", "calendar_label")
    token = on_iphone(:daniel)
    at_sample_time { get "/api/v1/coach/schedule", params: params, headers: bearer(token) }
    assert_equal [ true, "Apple Calendar connected" ], body.values_at("calendar_connected", "calendar_label")
    at_sample_time { get "/api/v1/coach/schedule", params: params, headers: auth(:new_coach) }
    assert_equal [ false, nil ], body.values_at("calendar_connected", "calendar_label")
  end

  test "Schedule's busy label names where the busy times came from" do
    params = { from: "2026-12-14", to: "2026-12-20" }
    at_sample_time { get "/api/v1/coach/schedule", params: params, headers: auth(:daniel) }
    assert_equal "Busy · Google Calendar", body["busy_label"]
    token = on_iphone(:daniel)
    at_sample_time { get "/api/v1/coach/schedule", params: params, headers: bearer(token) }
    assert_equal "Busy · Apple Calendar", body["busy_label"]
    at_sample_time { get "/api/v1/coach/schedule", params: params, headers: auth(:new_coach) }
    assert_nil body["busy_label"]
  end

  test "a Google Calendar that lost its access has no label on Schedule, the coach's screen or the Account row" do
    calendar_connections(:daniel).update!(access_lost_at: now)
    at_sample_time { get "/api/v1/coach/schedule", params: { from: "2026-12-14", to: "2026-12-20" }, headers: auth(:daniel) }
    assert_equal [ true, nil ], body.values_at("calendar_connected", "calendar_label")
    get "/api/v1/coach/calendar", headers: auth(:daniel)
    assert_equal [ true, nil ], body.values_at("access_lost", "calendar_label")

    calendar_connections(:lisa).update!(access_lost_at: now)
    with_google_calendar { get "/api/v1/student/account", headers: auth(:lisa) }
    assert_equal [ "access_lost", "Access lost. Connect again", nil ], body["google_calendar"].values_at("state", "line", "calendar_label")
  end

  test "the student's calendar screen: Apple Calendar on this iPhone, or on another, in the student's words" do
    token = on_iphone(:lisa)
    get "/api/v1/student/calendar", headers: bearer(token)
    assert_response :ok
    apple = body["apple"]
    assert_equal [ true, true, nil, nil ], apple.values_at("on", "on_this_iphone", "other_iphone", "blocks_label")
    assert_equal "Your lessons go into a calendar called HiCoach in Apple's Calendar app on this iPhone, and your coach's booking page " \
                 "shows the times you're busy. Only when you're busy leaves your iPhone, never what your events are.", apple["line"]
    assert_equal "Your coming lessons leave Apple Calendar on this iPhone, and your coach's booking page stops showing when you're busy.",
                 apple.dig("turn_off", "line")
    # Its state says Apple Calendar is on; Google's part is the switched-off one here (no Google keys).
    assert_equal [ "apple", "Apple Calendar on", nil ], body.values_at("state", "status_line", "connected")
    assert body["off"]

    get "/api/v1/student/calendar", headers: auth(:lisa)
    assert_equal [ true, false, "Apple Calendar is on, on another iPhone." ], [ *body["apple"].values_at("on", "on_this_iphone"), body.dig("apple", "other_iphone", "line") ]

    delete "/api/v1/calendar/phone", headers: bearer(token)
    get "/api/v1/student/calendar", headers: bearer(token)
    assert_equal [ false, false ], body["apple"].values_at("on", "on_this_iphone")
  end

  test "the Account row says Apple Calendar connected, also while Google Calendar is off here" do
    token = on_iphone(:lisa)
    get "/api/v1/student/account", headers: bearer(token)
    assert_equal [ "Google Calendar", "connected", "Apple Calendar connected", "Apple Calendar connected" ],
                 body["google_calendar"].values_at("label", "state", "line", "calendar_label")
    with_google_calendar do
      get "/api/v1/student/account", headers: marcus
      assert_equal [ "Not connected", nil ], body["google_calendar"].values_at("line", "calendar_label")
    end
  end

  test "the booking page's busy line: your Google Calendar for Google's, your calendar for an iPhone's, none without one" do
    calendar_connections(:lisa).update!(access_token: "acc", refresh_token: "ref", token_expires_at: t("2027-12-31 00:00"))
    CalendarBusyBlock.create!(calendar_connection: calendar_connections(:lisa), starts_at: t("2026-12-13 09:15"), ends_at: t("2026-12-13 09:45"))
    at_sample_time { get "/api/v1/student/coaches/daniel-reyes/booking", headers: auth(:lisa) }
    assert_equal "Busy for you: your Google Calendar has something then. You can still book it.", body["busy_line"]

    token = on_iphone(:lisa)
    send_busy(token, "2026-12-13 09:15", "2026-12-13 09:45")
    at_sample_time { get "/api/v1/student/coaches/daniel-reyes/booking", headers: bearer(token) }
    assert_equal "Busy for you: your calendar has something then. You can still book it.", body["busy_line"]
    at_sample_time do
      web_sign_in(users(:lisa), return_to: "/daniel-reyes")
      get "/daniel-reyes"
    end
    assert_includes response.body, "Busy for you: your calendar has something then. You can still book it."

    at_sample_time { get "/api/v1/student/coaches/daniel-reyes/booking", headers: marcus }
    assert_nil body["busy_line"]
  end

  test "the lesson link's warning names Google Calendar for Google's busy times" do
    CalendarBusyBlock.create!(calendar_connection: calendar_connections(:daniel), starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"))
    at_sample_time do
      get "/api/v1/coach/lesson_links/check", params: { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60 }, headers: auth(:daniel)
    end
    assert_equal [ "Your Google Calendar is busy then." ], body["warnings"]

    token = on_iphone(:daniel)
    send_busy(token, "2026-12-16 08:00", "2026-12-16 09:00")
    at_sample_time do
      get "/api/v1/coach/lesson_links/check", params: { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60 }, headers: bearer(token)
    end
    assert_equal [ "Your calendar is busy then." ], body["warnings"]
  end

  test "hicoach.app's calendar page with Apple Calendar on: the line and Turn off, which turns it off" do
    on_iphone(:lisa)
    web_sign_in(users(:lisa))
    get PAGE
    assert_select "title", "Apple Calendar · HiCoach"
    assert_select "h1", "Apple Calendar"
    assert_includes response.body, ERB::Util.html_escape("Your lessons go into a calendar called HiCoach in Apple's Calendar " \
                                                         "app on your iPhone, and your coach's booking page shows the times " \
                                                         "you're busy.")
    assert_not_includes response.body, "in your Google Calendar"
    assert_not_includes response.body, "this iPhone"
    assert_select "#calendar-state", text: "Apple Calendar is on, on your iPhone."
    assert_includes response.body, "Your lessons go into it while the HiCoach app is open there."
    assert_select "form[action='#{PAGE}/turn_off'] #calendar-turn-off",
                  "Your coming lessons leave Apple Calendar on your iPhone, and your coach's booking page stops showing when you're busy. " \
                  "Any events you added to the HiCoach calendar yourself are deleted too."
    assert_select "form[action='#{PAGE}/turn_off'] button", "Turn off"
    assert_select "form[action='#{PAGE}/disconnect']", 0
    assert_select "form[action='#{PAGE}/connect']", 0

    post "#{PAGE}/turn_off"
    assert_redirected_to PAGE
    assert_empty users(:lisa).calendar_connections.reload
    follow_redirect!
    assert_select ".web-notice", "Apple Calendar turned off."
    assert_select "form[action='#{PAGE}/turn_off']", 0

    # Pressed again after a lost answer, it says the same.
    post "#{PAGE}/turn_off"
    follow_redirect!
    assert_select ".web-notice", "Apple Calendar turned off."
  end

  test "hicoach.app's calendar page with Google Calendar on, or neither: no Apple line" do
    web_sign_in(users(:lisa))
    get PAGE
    assert_includes response.body, "Connected to lisa.moh@gmail.example."
    assert_not_includes response.body, "Apple Calendar is on"
    assert_select "title", "Google Calendar · HiCoach"
    calendar_connections(:lisa).destroy!
    get PAGE
    assert_select "h1", "Google Calendar"
    assert_select ".web-empty", text: /Connecting Google Calendar isn't available yet/
    assert_not_includes response.body, "Apple Calendar is on"
  end

  test "Turn off only turns off the signed-in person's own: another person's post and a signed-out one change nothing" do
    on_iphone(:lisa)
    post "#{PAGE}/turn_off"
    assert_redirected_to PAGE
    assert_equal [ "iphone" ], users(:lisa).calendar_connections.pluck(:provider)

    marcus
    web_sign_in(users(:marcus))
    get PAGE
    assert_select ".web-calendar-off" # signed in as Marcus, who has no calendar
    post "#{PAGE}/turn_off"
    assert_redirected_to PAGE
    assert_equal [ "iphone" ], users(:lisa).calendar_connections.pluck(:provider)
  end

  test "Turn off with two people on iPhones: the signed-in one's goes and the other's stays" do
    on_iphone(:lisa)
    marcus
    on_iphone(:marcus, phone_id: "iphone-marcus-made-up")
    web_sign_in(users(:marcus))
    post "#{PAGE}/turn_off"
    assert_redirected_to PAGE
    assert_empty users(:marcus).calendar_connections.reload
    assert_equal [ "iphone" ], users(:lisa).calendar_connections.pluck(:provider)
  end

  test "Turn off is refused without the page's own form token" do
    on_iphone(:lisa)
    web_sign_in(users(:lisa))
    ActionController::Base.allow_forgery_protection = true
    begin
      get PAGE
      assert_select "form[action='#{PAGE}/turn_off'] input[name='authenticity_token']", 1
      post "#{PAGE}/turn_off"
      assert_response :unprocessable_content
      assert_equal [ "iphone" ], users(:lisa).calendar_connections.pluck(:provider)
    ensure
      ActionController::Base.allow_forgery_protection = false
    end
  end

  test "turning Apple Calendar off on hicoach.app says to a coach what it does to the times students can book" do
    on_iphone(:daniel)
    web_sign_in(users(:daniel))
    get PAGE
    assert_select "#calendar-turn-off", "Your coming lessons leave Apple Calendar on your iPhone, and times you're busy stop blocking " \
                                        "lesson times. Any events you added to the HiCoach calendar yourself are deleted too."
  end
end
