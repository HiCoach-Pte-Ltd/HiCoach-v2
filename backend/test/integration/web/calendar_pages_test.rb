require "test_helper"

# A student's own Google Calendar in a browser (Joshua, 10 Dec 2026): connecting it at
# hicoach.app/account/calendar or after a first booking, and "Busy for you" on the booking page.
# Sat 12 Dec 2026, 8:45 am: Daniel teaches tennis at S$80 an hour; his Sun 13 Dec 9:00 am is free.
class WebCalendarPagesTest < ActionDispatch::IntegrationTest
  PATH = "/account/calendar".freeze
  BOOKING = "/daniel-reyes".freeze

  setup { CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000) }

  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def lisa = users(:lisa)

  def tom
    @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591239876")
  end

  def sign_in_as(user, return_to: PATH)
    post "/auth/password", params: { email: user.email, password: "correct-horse", return_to: return_to }
    assert_redirected_to return_to
  end

  test "signed out, the page asks to sign in, and nothing can be connected" do
    get PATH
    assert_includes response.body, "Sign in to add your lessons to your Google Calendar."
    post "#{PATH}/connect"
    assert_redirected_to PATH
  end

  test "the Account tab links to it; connecting goes to Google and comes back to the page" do
    with_google_calendar do
      sign_in_as(tom)
      get "/account"
      assert_includes response.body, %(href="#{PATH}")

      get PATH
      assert_includes response.body, "Connect Google Calendar"
      post "#{PATH}/connect"
      assert_match %r{\Ahttps://accounts\.google\.example/auth\?}, response.location
      state = Rack::Utils.parse_query(URI(response.location).query).fetch("state")

      get "/calendar/google/return", params: { code: "the-code", state: state }
      assert_redirected_to "#{PATH}?calendar=connected"
      follow_redirect!
      assert_includes response.body, "Google Calendar connected. Your lessons appear in it within a minute."
      assert_includes response.body, "Connected to daniel.reyes@gmail.example."
      assert_select ".web-box > a[href='#{Student::CalendarPage::APPLE_SYNC}']", "Open Google's page"
      assert tom.calendar_connections.readable.exists?

      get "/calendar/google/return", params: { error: "access_denied", state: state }
      assert_redirected_to "#{PATH}?calendar=cancelled"

      # A note that has run out says nobody; the browser's own sign-in still brings Tom back here,
      # not to the coach app.
      travel 16.minutes
      get "/calendar/google/return", params: { code: "the-code", state: state }
      assert_redirected_to "#{PATH}?calendar=expired"

      # Finished in another browser that isn't signed in: the note still says a student started it.
      reset!
      get "/calendar/google/return", params: { code: "the-code", state: state }
      assert_redirected_to "#{PATH}?calendar=expired"
    end
  end

  test "Google's answer connects only the browser signed in as the person who asked" do
    with_google_calendar do
      sign_in_as(tom)
      post "#{PATH}/connect"
      state = Rack::Utils.parse_query(URI(response.location).query).fetch("state")
      back = -> { get "/calendar/google/return", params: { code: "the-code", state: state } }

      # A browser signed in as nobody, then as someone else.
      reset!
      back.call
      assert_redirected_to "#{PATH}?calendar=other_login"
      sign_in_as(lisa)
      back.call
      assert_redirected_to "#{PATH}?calendar=other_login"
      follow_redirect!
      assert_includes response.body, "That was started from a different sign-in, so nothing was connected. Connect again here."
      assert_empty tom.calendar_connections
      assert_equal [ calendar_connections(:lisa).id ], lisa.calendar_connections.ids

      # Said to be from the phone app, it still connects nobody else.
      get "/calendar/google/return", params: { code: "the-code", state: "phone.#{state.delete_prefix('student.')}" }
      assert_redirected_to "/calendar/google/phone?calendar=other_login"
      assert_empty tom.calendar_connections
    end
  end

  # Google takes its code once.
  test "Google's return loaded again says connected again, and waits for the first while it is going" do
    was, Rails.cache = Rails.cache, ActiveSupport::Cache::MemoryStore.new
    with_google_calendar do |google|
      codes = []
      google.define_singleton_method(:exchange) do |code:, **given|
        raise GoogleCalendar::Unavailable, "used" if codes.include?(code)

        codes << code
        super(code: code, **given)
      end
      sign_in_as(tom)
      post "#{PATH}/connect"
      state = Rack::Utils.parse_query(URI(response.location).query).fetch("state")
      2.times do
        get "/calendar/google/return", params: { code: "the-code", state: state }
        assert_redirected_to "#{PATH}?calendar=connected"
      end

      # Loaded again before the first has answered.
      first = Queue.new
      connecting = GoogleCalendar::Connect.instance_method(:call)
      GoogleCalendar::Connect.define_method(:call) { first << true; sleep 0.5; "connected" }
      going = Thread.new { GoogleCalendar.connect(tom, code: "next", now: Time.current) }
      first.pop
      assert_equal "connected", GoogleCalendar.connect(tom, code: "next", now: Time.current)
      assert_equal "connected", going.value
      assert_empty first, "it connected once"
    ensure
      GoogleCalendar::Connect.define_method(:call, connecting) if connecting
    end
  ensure
    Rails.cache = was
  end

  test "a coach's note that has run out, in a browser not signed in, still goes to the coach app" do
    with_google_calendar do
      state = GoogleCalendar.state_for(users(:daniel))
      travel 16.minutes
      get "/calendar/google/return", params: { code: "the-code", state: state }
      assert_redirected_to GoogleCalendar.app_url("expired")
    end
  end

  test "switched off on this site, the page says so and leads to the lessons" do
    sign_in_as(tom)
    get PATH
    assert_select ".web-empty", text: /Until then, your lessons and their times are under Lessons\./
    assert_select ".web-empty a[href='/lessons']", "See your lessons"
    assert_select "form[action='#{PATH}/connect']", 0
  end

  test "disconnecting" do
    sign_in_as(lisa)
    get PATH
    assert_includes response.body, "Connected to lisa.moh@gmail.example."
    post "#{PATH}/disconnect"
    assert_redirected_to PATH
    assert_empty lisa.calendar_connections.reload
    follow_redirect!
    assert_select ".web-notice", "Google Calendar disconnected."
  end

  test "disconnecting while Google is down says the lessons may still be there, and how to remove them" do
    travel_to t("2026-12-12 08:45")
    connection = calendar_connections(:lisa)
    connection.update!(access_token: "acc", refresh_token: "ref", token_expires_at: 1.year.from_now)
    with_google_calendar do |google|
      GoogleCalendar::WriteLessons.new(connection, now: Time.current).call
      google.down = true
      sign_in_as(lisa)
      post "#{PATH}/disconnect"
      follow_redirect!
      assert_select ".web-notice", "Google Calendar disconnected, but your coming lessons may still be in it. To remove them, delete the " \
                                   "calendar called HiCoach in Google Calendar, or connect again later and then disconnect."
    end
    assert_empty lisa.calendar_connections.reload
  end

  test "another Google account while Google won't take the first one's lessons away: the page says where they are and how to remove them" do
    travel_to t("2026-12-12 08:45")
    connection = calendar_connections(:lisa)
    connection.update!(access_token: "acc", refresh_token: "ref", token_expires_at: 1.year.from_now)
    with_google_calendar do |google|
      GoogleCalendar::WriteLessons.new(connection, now: Time.current).call
      sign_in_as(lisa)
      post "#{PATH}/connect"
      state = Rack::Utils.parse_query(URI(response.location).query).fetch("state")
      google.stub(:delete_event, ->(*) { raise GoogleCalendar::Unavailable, "down" }) do
        get "/calendar/google/return", params: { code: "the-code", state: state }
      end
      assert_redirected_to "#{PATH}?calendar=connected_left"
      follow_redirect!
      assert_select ".web-notice", "Google Calendar connected, but your coming lessons may still be in the Google account you used before too. " \
                                   "To remove them, delete the calendar called HiCoach in that account's Google Calendar."
      assert_includes response.body, "Connected to daniel.reyes@gmail.example."
      get "/api/v1/student/calendar", params: { calendar: "connected_soon" }, headers: auth(:lisa)
      assert_equal "Google Calendar connected. Your coming lessons are also still in the Google account you used before. HiCoach takes " \
                   "them out once Google answers.", response.parsed_body["result_line"]
    end
  end

  test "the booking page marks the times the student is busy, and they can still be booked" do
    calendar_connections(:lisa).update!(access_token: "acc", refresh_token: "ref", token_expires_at: t("2027-12-31 00:00"))
    CalendarBusyBlock.create!(calendar_connection: calendar_connections(:lisa), starts_at: t("2026-12-13 09:15"), ends_at: t("2026-12-13 09:45"))
    at_sample_time do
      sign_in_as(lisa, return_to: BOOKING)
      get BOOKING
      assert_includes response.body, "Busy for you: your Google Calendar has something then. You can still book it."
      assert_equal 1, response.body.scan("web-time web-time-busy").size
    end
  end

  test "moving a lesson and picking another time for a skipped week mark them too, in the app and here; not for a calendar HiCoach can't read" do
    connection = calendar_connections(:lisa)
    connection.update!(access_token: "acc", refresh_token: "ref", token_expires_at: t("2027-12-31 00:00"))
    CalendarBusyBlock.create!(calendar_connection: connection, starts_at: t("2026-12-16 07:45"), ends_at: t("2026-12-16 08:00"))
    line = "Busy for you: your Google Calendar has something then. You can still book it."
    # Wed 16 Dec, 7:00 am and 7:30 am: an hour from either runs into it. 8:00 am starts as it ends.
    marked = [ [ "7:00 am", "Busy for you" ], [ "7:30 am", "Busy for you" ], [ "8:00 am", nil ] ]
    at_sample_time do
      sign_in_as(lisa)
      dec_19 = lessons(:chloe_dec_19)
      week = SkippedWeeks.for_user(lisa, now: Time.current).first
      pages = { "/home/lessons/#{dec_19.id}/move?scope=this_lesson" => "/api/v1/student/lessons/#{dec_19.id}/move?scope=this_lesson",
                "/home/weeks/#{week.id}" => "/api/v1/student/skipped_weeks/#{week.id}" }
      pages.each do |web, api|
        get web
        assert_select ".web-hint", text: line, count: 1
        assert_equal %w[2026-12-16T07:00:00+08:00 2026-12-16T07:30:00+08:00],
                     css_select(".web-time-busy input[name='times[]']").map { _1["value"] }.uniq, web
        get api, headers: auth(:lisa)
        sheet = response.parsed_body
        assert_equal line, sheet["busy_line"]
        assert_equal marked, sheet["days"].find { _1["label"] == "Wed 16 Dec" }["slots"].first(3).map { _1.values_at("label", "busy_label") }, api
      end

      # Google stopped HiCoach's access: the times show without it, as on the booking page.
      connection.update!(access_token: nil, refresh_token: nil)
      pages.each do |web, api|
        get web
        assert_select ".web-time-busy", count: 0
        assert_not_includes response.body, "Busy for you"
        get api, headers: auth(:lisa)
        assert_nil response.parsed_body["busy_line"]
      end
    end
  end

  test "after a first booking, connecting is offered; not after a later one" do
    with_google_calendar do
      at_sample_time do
        sign_in_as(tom, return_to: BOOKING)
        post "#{BOOKING}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
        follow_redirect!
        assert_includes response.body, "Add your lessons to Google Calendar"

        post "#{BOOKING}/book", params: { times: [ "2026-12-13T07:00:00+08:00" ] }
        follow_redirect!
        assert_not_includes response.body, "Add your lessons to Google Calendar"
      end
    end
  end

  test "after a first booking with Google off, the website offers nothing" do
    at_sample_time do
      sign_in_as(tom, return_to: BOOKING)
      post "#{BOOKING}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
      follow_redirect!
      assert_not_includes response.body, "Add your lessons to Google Calendar"
    end
  end

  test "a page left open while Google was switched off: Connect says that it can't be reached, not nothing" do
    sign_in_as(tom)
    post "#{PATH}/connect"
    follow_redirect!
    assert_select ".web-notice", "Google didn't answer just now. Try again in a minute."
  end

  test "when Google stopped HiCoach's access the page says so above the button to connect again" do
    lost = "Google stopped HiCoach's access to your calendar. Connect again to keep your lessons in it."
    connection = calendar_connections(:lisa)
    connection.lose_access!(t("2026-12-12 07:00"))
    with_google_calendar do
      sign_in_as(lisa)
      get PATH
      assert_select ".web-alert p[role=alert]", lost
      assert_select "form[action='#{PATH}/connect'] h2", "Access lost. Connect again"
      sign_in_as(tom)
      get PATH
      assert_select ".web-alert", 0
    end
  end

  test "Google's answer with neither a code nor an error connects nothing, and says so" do
    with_google_calendar do
      sign_in_as(tom)
      post "#{PATH}/connect"
      get "/calendar/google/return", params: { state: Rack::Utils.parse_query(URI(response.location).query).fetch("state") }
      follow_redirect!
      assert_select ".web-notice", "Nothing was connected. You can connect any time."
      assert_empty tom.calendar_connections
    end
  end

  test "the page that opens the phone app again says whether there is a step left" do
    get "/calendar/google/phone", params: { finish_code: "abc" }
    assert_select ".web-head", /One more step.*finish connecting Google Calendar\./m
    get "/calendar/google/phone", params: { calendar: "cancelled" }
    assert_select ".web-head", /Google Calendar isn't connected.*see why and try again\./m
  end
end
