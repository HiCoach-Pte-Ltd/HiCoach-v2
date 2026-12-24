require "test_helper"
require "minitest/mock"

# "Google Calendar" in the app (piece A9, 5, server part): hicoach.app/account/calendar as JSON, in the page's
# words, connecting through Google's page and back into the app at the student's own screen, and
# disconnecting. Sat 12 Dec 2026, 8:45 am. Lisa Moh's fixture connection is lisa.moh@gmail.example (no tokens);
# Marcus Tan has none. Daniel Reyes is a coach. GoogleCalendar::Fake answers for Google as
# daniel.reyes@gmail.example.
class StudentCalendarApiTest < ActionDispatch::IntegrationTest
  CALENDAR = "/api/v1/student/calendar".freeze
  CONNECT = "#{CALENDAR}/connect".freeze
  STUDENT_APP = "com.app.hicoach://app/my/account/calendar".freeze

  def lisa = users(:lisa)
  def marcus = users(:marcus)
  def body = response.parsed_body
  def error = body["error"].values_at("code", "message")

  setup { travel_to t("2026-12-12 08:45") }

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  # Asks to connect and gives back the note in Google's address.
  def connect_state(as, from: nil)
    post CONNECT, params: { from: from, finishes: true }.compact, headers: auth(as), as: :json
    assert_response :ok
    assert_match %r{\Ahttps://accounts\.google\.example/auth\?}, body["url"]
    query = URI.decode_www_form(URI(body["url"]).query).to_h
    assert_equal "https://hicoach.app/calendar/google/return", query["redirect_uri"]
    query.fetch("state")
  end

  # Google's answer to the note, as it reaches the app: the code in the address the browser was sent to.
  def finish_code(state, code: "the-code")
    get "/calendar/google/return", params: { code: code, state: state }
    CGI.unescape(response.location[/[?&]finish_code=([^&]+)/, 1].to_s).presence
  end

  # The app sends it back, signed in as someone.
  def finish(as, code)
    post "/api/v1/calendar/google/finish", params: { finish_code: code }, headers: auth(as), as: :json
    assert_response :ok
    body.fetch("result")
  end

  def staff_switch_off(user) = Admin::AccountSwitches.off(user, reason: "Asked to be shut out", by: users(:nina), now: Time.current)

  test "switched off on the server: the page's lines with the way to the lessons, and connecting is refused" do
    get CALENDAR, headers: auth(:marcus)
    assert_response :ok
    assert_matches_example "student_calendar_off.json", body
    assert_equal({ "line" => "Connecting Google Calendar isn't available yet",
                   "next_line" => "Until then, your lessons and their times are under Lessons.", "next_label" => "See your lessons" }, body["off"])
    assert_equal [ false, nil, nil ], body.values_at("available", "connected", "connect")

    post CONNECT, params: { from: "phone" }, headers: auth(:marcus), as: :json
    assert_response :service_unavailable
    assert_equal [ "calendar_off", "Google Calendar can't be connected here yet." ], error

    # As on hicoach.app, a calendar already connected is still shown, with Disconnect.
    get CALENDAR, headers: auth(:lisa)
    assert_equal [ false, "Connected to lisa.moh@gmail.example.", nil ], [ body["available"], body.dig("connected", "line"), body["off"] ]
  end

  test "connected: the account, what happens to lessons there, Apple's Calendar and Disconnect" do
    with_google_calendar do
      get CALENDAR, params: { calendar: "connected" }, headers: auth(:lisa)
    end
    assert_response :ok
    assert_matches_example "student_calendar.json", body
    assert_equal [ "Google Calendar", true, "connected", "Connected to lisa.moh@gmail.example", "lisa.moh@gmail.example" ],
                 body.values_at("title", "available", "state", "status_line", "google_account")
    assert_equal "Google Calendar connected. Your lessons appear in it within a minute.", body["result_line"]
    assert_equal [ "Disconnect", "https://calendar.google.com/calendar/syncselect" ], body["connected"].values_at("disconnect_label", "apple_url")
    assert_equal [ nil, nil ], body.values_at("connect", "off")
  end

  test "not connected, or Google stopped HiCoach's access: the button to connect; a result it doesn't know says nothing" do
    with_google_calendar do
      get CALENDAR, params: { calendar: "https://elsewhere.example" }, headers: auth(:marcus)
      assert_equal [ "not_connected", "Not connected", nil, nil ], body.values_at("state", "status_line", "google_account", "result_line")
      assert_equal({ "lost_line" => nil, "button" => "Connect Google Calendar" }, body["connect"])

      calendar_connections(:lisa).update!(access_lost_at: Time.current)
      get CALENDAR, params: { calendar: "expired" }, headers: auth(:lisa)
      assert_equal [ "access_lost", "Access lost. Connect again", nil ], body.values_at("state", "status_line", "connected")
      assert_equal "Google stopped HiCoach's access to your calendar. Connect again to keep your lessons in it.", body.dig("connect", "lost_line")
      assert_equal "That took too long. Connect again.", body["result_line"]
    end
  end

  test "from the phone: Google's page, then back into the app at the student's screen, also when the note has run out" do
    with_google_calendar do
      state = connect_state(:marcus, from: "phone")

      code = finish_code(state)
      assert_redirected_to "/calendar/google/phone?finish_code=#{CGI.escape(code)}&for=student"
      follow_redirect!
      assert_response :ok
      assert_equal "no-referrer", response.headers["Referrer-Policy"]
      assert_select ".web-main-detail", text: /Go back to the HiCoach app to finish connecting Google Calendar\./
      assert_select "a[href=?]", "#{STUDENT_APP}?finish_code=#{CGI.escape(code)}", text: "Open HiCoach"
      assert_select "meta[http-equiv=refresh][content=?]", "0;url=#{STUDENT_APP}?finish_code=#{CGI.escape(code)}"
      assert_empty marcus.calendar_connections

      # The app finishes, then opens its screen with the result.
      assert_equal "connected", finish(:marcus, code)
      assert marcus.calendar_connections.readable.exists?
      get CALENDAR, params: { calendar: "connected" }, headers: auth(:marcus)
      assert_equal [ "Google Calendar connected. Your lessons appear in it within a minute.", "Connected to daniel.reyes@gmail.example." ],
                   [ body["result_line"], body.dig("connected", "line") ]

      travel 16.minutes
      get "/calendar/google/return", params: { code: "the-code", state: state }
      assert_redirected_to "/calendar/google/phone?calendar=expired&for=student"
      get "/calendar/google/return", params: { error: "access_denied", state: connect_state(:marcus, from: "phone") }
      assert_redirected_to "/calendar/google/phone?calendar=cancelled&for=student"
    end
  end

  test "from the app in a browser, Google sends the student back to the app's own screen" do
    with_google_calendar do
      code = finish_code(connect_state(:marcus, from: "web"))
      assert_redirected_to "https://coach.hicoach.app/#/my/account/calendar?finish_code=#{CGI.escape(code)}"
      get "/calendar/google/return", params: { error: "access_denied", state: connect_state(:marcus) }
      assert_redirected_to "https://coach.hicoach.app/#/my/account/calendar?calendar=cancelled"
    end
  end

  test "an app that can't finish connecting is told to update, and is given no page of Google's" do
    with_google_calendar do
      [ [ CONNECT, :marcus ], [ "/api/v1/coach/calendar/connect", :daniel ] ].each do |path, who|
        post path, params: { from: "phone" }, headers: auth(who), as: :json
        assert_response :conflict
        assert_equal [ "calendar_update", "Update HiCoach to connect Google Calendar. In a browser, refresh the page." ], error
        assert_nil body["url"]
      end
    end
  end

  test "Google's answer connects only the person who asked, signed in where it comes back" do
    with_google_calendar do |google|
      code = finish_code(connect_state(:marcus, from: "phone"))
      # Someone else said yes on the page Marcus was given: their app can't connect it, to him or to them.
      assert_equal "other_login", finish(:lisa, code)
      assert_equal [ calendar_connections(:lisa).id ], lisa.calendar_connections.ids
      assert_empty marcus.calendar_connections
      post "/api/v1/calendar/google/finish", params: { finish_code: code }, as: :json
      assert_response :unauthorized

      assert_equal "expired", finish(:marcus, "made-up")
      assert_equal "expired", finish(:marcus, nil)
      google.scopes = GoogleCalendar::SCOPES.first(2)
      assert_equal "not_allowed", finish(:marcus, code)
      google.scopes = GoogleCalendar::SCOPES
      travel 16.minutes
      assert_equal "expired", finish(:marcus, code)
      assert_empty marcus.calendar_connections
    end
    assert_equal "unavailable", finish(:marcus, "any")
  end

  test "the same answer sent twice says the same, though Google takes its code once" do
    with_google_calendar do |google|
      code = finish_code(connect_state(:marcus, from: "phone"))
      Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new) do
        assert_equal "connected", finish(:marcus, code)
        google.down = true
        assert_equal "connected", finish(:marcus, code)
      end
    end
    # His first account, told once.
    assert_equal({ "to_coach" => false, "another" => false }, Notification.where(user: marcus, kind: "google_calendar_connected").sole.data)
  end

  test "a coach connecting from the student's screen in the phone app goes back to the coach's calendar screen" do
    with_google_calendar do
      code = finish_code(connect_state(:daniel, from: "phone"))
      assert_redirected_to "/calendar/google/phone?finish_code=#{CGI.escape(code)}"
      follow_redirect!
      assert_select "a[href=?]", "com.app.hicoach://app/settings/calendar?finish_code=#{CGI.escape(code)}", text: "Open HiCoach"
    end
  end

  test "the page that opens the phone app opens only the student's or the coach's calendar screen" do
    get "/calendar/google/phone", params: { calendar: "not_allowed", for: "student" }
    assert_select "h1", "Google Calendar isn't connected"
    assert_select "a[href=?]", "#{STUDENT_APP}?calendar=not_allowed"

    get "/calendar/google/phone", params: { calendar: "connected", for: "https://elsewhere.example" }
    assert_select "a[href=?]", "com.app.hicoach://app/settings/calendar?calendar=connected"

    get "/calendar/google/phone", params: { finish_code: "\"><b>hi" }
    assert_select "a[href=?]", "com.app.hicoach://app/settings/calendar?calendar=unavailable"
  end

  test "a note whose account was switched off since connects nothing, also once it is switched on again" do
    with_google_calendar do
      state = connect_state(:marcus, from: "phone")
      code = finish_code(state)
      staff_switch_off(marcus)
      get "/calendar/google/return", params: { code: "the-code", state: state }
      assert_redirected_to "/calendar/google/phone?calendar=expired&for=student"

      Admin::AccountSwitches.on(marcus, by: users(:nina), now: Time.current)
      get "/calendar/google/return", params: { code: "the-code", state: state }
      assert_redirected_to "/calendar/google/phone?calendar=expired&for=student"
      assert_equal "expired", finish(:marcus, code)
      assert_empty marcus.calendar_connections
    end
  end

  test "the app's note connects nobody where it comes back, whoever is signed in there, and a changed one is no note" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591239876")
    with_google_calendar do
      state = connect_state(:marcus)
      [ tom, marcus ].each do |here|
        post "/auth/password", params: { email: here.email, password: "correct-horse", return_to: "/account/calendar" }
        assert finish_code(state)
        assert_equal [ 0, 0 ], [ marcus.calendar_connections.count, tom.calendar_connections.count ]
      end

      get "/calendar/google/return", params: { code: "the-code", state: "phone.student.#{state.reverse}" }
      assert_redirected_to "/calendar/google/phone?calendar=expired&for=student"
      assert_empty tom.calendar_connections
    end
  end

  # The prefix sits outside the signature, so anyone can change it. It only picks which phone page opens
  # (GoogleCalendar.phone_page); who is connected is the signed note's.
  test "a coach's note given the student's prefix still finishes only for the coach, and opens the student's phone page" do
    with_google_calendar do
      state = connect_state(:daniel, from: "phone")
      assert state.start_with?("phone.") && !state.start_with?("phone.student.")

      code = finish_code("phone.student.#{state.delete_prefix('phone.')}")
      assert_redirected_to "/calendar/google/phone?finish_code=#{CGI.escape(code)}&for=student"
      assert_equal %w[other_login connected], [ finish(:marcus, code), finish(:daniel, code) ]
      assert_equal [ users(:daniel).id ], CalendarConnection.readable.pluck(:user_id)
    end
  end

  test "a student's note given the coach's prefix still finishes only for that student, and opens the coach's phone page" do
    with_google_calendar do
      state = connect_state(:marcus, from: "phone")
      assert state.start_with?("phone.student.")

      code = finish_code("phone.#{state.delete_prefix('phone.student.')}")
      assert_redirected_to "/calendar/google/phone?finish_code=#{CGI.escape(code)}"
      assert_equal %w[other_login connected], [ finish(:daniel, code), finish(:marcus, code) ]
      assert_equal [ marcus.id ], CalendarConnection.readable.pluck(:user_id)
    end
  end

  test "a coach disconnecting on the student's screen ends the coach side's connection too" do
    calendar_connections(:daniel).update!(access_token: "acc", refresh_token: "ref", token_expires_at: t("2027-12-31 00:00"))
    with_google_calendar do |google|
      get "/api/v1/coach/calendar", headers: auth(:daniel)
      assert_equal [ true, "daniel.reyes@gmail.example" ], body.values_at("connected", "google_account")

      delete CALENDAR, headers: auth(:daniel)
      assert_response :ok
      assert_equal [ "Google Calendar disconnected.", "not_connected" ], [ body["notice"], body.dig("screen", "state") ]
      assert_equal [ "ref" ], google.revoked

      get "/api/v1/coach/calendar", headers: auth(:daniel)
      assert_response :ok
      assert_equal [ false, nil ], body.values_at("connected", "google_account")
    end
    assert_empty users(:daniel).calendar_connections.reload
    assert calendar_connections(:lisa).reload
  end

  test "disconnecting gives up the access at Google and answers the screen with hicoach.app's notice; sent twice, the same" do
    calendar_connections(:lisa).update!(access_token: "acc", refresh_token: "ref", token_expires_at: t("2027-12-31 00:00"))
    CalendarBusyBlock.create!(calendar_connection: calendar_connections(:lisa), starts_at: t("2026-12-13 09:15"), ends_at: t("2026-12-13 09:45"))
    with_google_calendar do |google|
      2.times do
        delete CALENDAR, headers: auth(:lisa)
        assert_response :ok
        assert_matches_example "student_calendar_disconnected.json", body
        assert_equal [ "Google Calendar disconnected.", "not_connected", "Connect Google Calendar" ],
                     [ body["notice"], body.dig("screen", "state"), body.dig("screen", "connect", "button") ]
      end
      assert_equal [ "ref" ], google.revoked
    end
    assert_empty lisa.calendar_connections.reload
    assert_empty lisa.calendar_busy_blocks
  end

  test "a coach's login has its own calendar here, as on hicoach.app; a student's login has no coach screen" do
    get CALENDAR, headers: auth(:daniel)
    assert_response :ok
    assert_equal [ "connected", "Connected to daniel.reyes@gmail.example." ], [ body["state"], body.dig("connected", "line") ]

    get "/api/v1/coach/calendar", headers: auth(:lisa)
    assert_response :forbidden
    post "/api/v1/coach/calendar/connect", params: { from: "phone" }, headers: auth(:lisa), as: :json
    assert_response :forbidden
    delete "/api/v1/coach/calendar", headers: auth(:lisa)
    assert_response :forbidden
    assert calendar_connections(:lisa).reload
  end

  test "signed out" do
    get CALENDAR
    assert_response :unauthorized
    post CONNECT, params: { from: "phone" }, as: :json
    assert_response :unauthorized
    delete CALENDAR
    assert_response :unauthorized
    assert calendar_connections(:lisa).reload
  end
end
