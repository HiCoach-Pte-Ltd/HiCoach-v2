require "test_helper"

# The coach's Google Calendar (spec, "Google Calendar sync", 9 Dec 2026): connecting it through
# Google's page, the calendars whose busy times block lesson times, Google stopping HiCoach's
# access, and disconnecting. Daniel's fixture connection holds no tokens yet.
class CoachCalendarApiTest < ActionDispatch::IntegrationTest
  MAIN = GoogleCalendar::Fake::MAIN
  FAMILY = "family@group.calendar.example".freeze

  def daniel = users(:daniel)
  def now = t("2026-12-12 08:45")
  def page = response.parsed_body
  def span(from, to) = GoogleCalendar::Span.new(starts_at: t(from), ends_at: t(to))
  def busy = daniel.calendar_busy_blocks.where("ends_at > ?", now).order(:starts_at).map { [ _1.starts_at, _1.ends_at ] }
  def back_to_app(result) = "https://coach.hicoach.app/#/settings/calendar?calendar=#{result}"

  # Daniel asks to connect, says yes on Google's page and comes back with a code, which the app finishes with.
  def connect
    post "/api/v1/coach/calendar/connect", params: { finishes: true }, headers: auth(:daniel), as: :json
    assert_response :ok
    state = URI.decode_www_form(URI(page["url"]).query).to_h.fetch("state")
    @result = come_back(state)
    state
  end

  # Google's answer to the note reaches the app, and the app sends it with Daniel's sign-in.
  def come_back(state, code: "the-code")
    get "/calendar/google/return", params: { code: code, state: state }
    assert_match %r{\Ahttps://coach\.hicoach\.app/#/settings/calendar\?finish_code=}, response.location
    post "/api/v1/calendar/google/finish", params: { finish_code: CGI.unescape(response.location.split("=", 2).last) }, headers: auth(:daniel), as: :json
    assert_response :ok
    page.fetch("result")
  end

  test "while Google Calendar is off: the screen says so, connecting is refused, Google's return goes back to the app" do
    get "/api/v1/coach/calendar", headers: auth(:daniel)
    assert_response :ok
    assert_equal [ false, true, "daniel.reyes@gmail.example", [] ], [ page["available"], page["connected"], page["google_account"], page["calendars"] ]

    post "/api/v1/coach/calendar/connect", params: { finishes: true }, headers: auth(:daniel), as: :json
    assert_response :service_unavailable
    assert_equal "calendar_off", page.dig("error", "code")

    get "/calendar/google/return", params: { code: "c", state: "s" }
    assert_redirected_to back_to_app("unavailable")
  end

  test "a coach with no calendar sees the button to connect one" do
    with_google_calendar do
      get "/api/v1/coach/calendar", headers: auth(:new_coach)
      assert_equal({ "available" => true, "connected" => false, "google_account" => nil, "access_lost" => false, "busy_read_at" => nil,
                     "lessons_written" => false, "calendars" => [] }, page.except("calendar_label", "apple"))
    end
  end

  test "connecting: the main calendar blocks lesson times, its busy times replace the old ones, and the coach goes back to the app" do
    with_google_calendar do |google|
      google.busy_times = { MAIN => [ span("2026-12-14 10:00", "2026-12-14 11:00") ], FAMILY => [ span("2026-12-16 18:00", "2026-12-16 20:00") ] }
      travel_to(now) { connect }
      assert_equal "connected", @result

      connection = daniel.calendar_connections.sole
      assert connection.access_token.present? && connection.refresh_token.present?
      assert_equal [ MAIN ], connection.blocking_ids
      assert_equal now, connection.busy_read_at
      # Only the main calendar counts, and the fixture's Tuesday evening is gone.
      assert_equal [ [ t("2026-12-14 10:00"), t("2026-12-14 11:00") ] ], busy
      # Twelve weeks ahead, asked in parts of four weeks.
      assert_equal [ t("2026-12-12 08:00"), t("2027-01-09 08:00"), t("2027-02-06 08:00") ], google.questions.map { _1[:from] }
      assert_equal t("2027-03-06 08:00"), google.questions.last[:to]

      get "/api/v1/coach/calendar", headers: auth(:daniel)
      assert_matches_example "coach_calendar.json", page
      assert_equal [ [ MAIN, true, true ], [ FAMILY, false, false ] ], page["calendars"].map { [ _1["id"], _1["main"], _1["blocks"] ] }
    end
  end

  test "the coach chooses which calendars block lesson times; busy times are read again at once" do
    with_google_calendar do |google|
      google.busy_times = { MAIN => [ span("2026-12-14 10:00", "2026-12-14 11:00") ], FAMILY => [ span("2026-12-14 10:30", "2026-12-14 12:00") ] }
      travel_to(now) do
        connect
        patch "/api/v1/coach/calendar", params: { blocking_ids: [ MAIN, FAMILY ] }, headers: auth(:daniel), as: :json
        assert_response :ok
        assert_equal [ true, true ], page["calendars"].map { _1["blocks"] }
        # Busy in both at once counts once.
        assert_equal [ [ t("2026-12-14 10:00"), t("2026-12-14 12:00") ] ], busy

        patch "/api/v1/coach/calendar", params: { blocking_ids: [ "someone-else@example" ] }, headers: auth(:daniel), as: :json
        assert_response :unprocessable_entity
        assert_equal "calendar_pick", page.dig("error", "code")

        # A phone that still shows both as unticked ticks one: the other stays as it is now.
        patch "/api/v1/coach/calendar", params: { blocking_ids: [ MAIN ] }, headers: auth(:daniel), as: :json
        patch "/api/v1/coach/calendar", params: { blocking_ids: [ FAMILY ], changed: [ FAMILY ] }, headers: auth(:daniel), as: :json
        assert_equal [ true, true ], page["calendars"].map { _1["blocks"] }
        patch "/api/v1/coach/calendar", params: { blocking_ids: [], changed: [ MAIN ] }, headers: auth(:daniel), as: :json
        assert_equal [ false, true ], page["calendars"].map { _1["blocks"] }
        patch "/api/v1/coach/calendar", params: { blocking_ids: [ "someone-else@example" ], changed: [ "someone-else@example" ] },
                                        headers: auth(:daniel), as: :json
        assert_equal "calendar_pick", page.dig("error", "code")

        patch "/api/v1/coach/calendar", params: { blocking_ids: [] }, headers: auth(:daniel), as: :json
        assert_response :ok
        assert_empty busy
      end
    end
  end

  test "connecting again keeps the coach's choice; another account replaces the first, whose lessons to come and access go" do
    with_google_calendar do |google|
      travel_to(now) do
        connect
        daniel.calendar_connections.sole.update!(blocking_ids: [ FAMILY ])
        connect
        assert_equal [ FAMILY ], daniel.calendar_connections.sole.blocking_ids
        told = -> { Notification.where(user: users(:daniel), kind: "google_calendar_connected").order(:created_at).map { _1.data["another"] } }
        assert_equal [ false ], told.call, "the same account connected again says nothing"

        first = daniel.calendar_connections.sole
        CalendarEventsJob.perform_now(first.id, now: now)
        assert_not_empty google.titles(first.reload.hicoach_calendar_id)

        google.calendar_list = [ GoogleCalendar::Calendar.new(id: "daniel.work@example", name: "Work", main: true) ]
        connect
        assert_empty google.titles(first.hicoach_calendar_id), "the first account keeps no lessons HiCoach can't change any more"
        assert_equal [ first.refresh_token ], google.revoked
        assert_equal [ false, true ], told.call
        assert_equal [ [ "daniel.work@example", [ "daniel.work@example" ] ] ], daniel.calendar_connections.map { [ _1.google_account, _1.blocking_ids ] }
      end
    end
  end

  test "another account while Google won't take the first one's lessons away: the answer says so, also asked again, and no access is kept" do
    was = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    with_google_calendar do |google|
      travel_to(now) do
        connect
        first = daniel.calendar_connections.sole
        CalendarEventsJob.perform_now(first.id, now: now)
        google.calendar_list = [ GoogleCalendar::Calendar.new(id: "daniel.work@example", name: "Work", main: true) ]
        google.stub(:delete_event, ->(*) { raise GoogleCalendar::Unavailable, "down" }) do
          post "/api/v1/coach/calendar/connect", params: { finishes: true }, headers: auth(:daniel), as: :json
          state = URI.decode_www_form(URI(page["url"]).query).to_h.fetch("state")
          2.times { assert_equal "connected_left", come_back(state, code: "another") }
        end
        assert_equal [ "daniel.work@example" ], daniel.calendar_connections.map(&:google_account)
        assert_equal [ first.refresh_token ], google.revoked
      end
    end
  ensure
    Rails.cache = was
  end

  test "a coach who started in the phone app is brought back to it, also when the link has run out" do
    with_google_calendar do
      travel_to(now) do
        post "/api/v1/coach/calendar/connect", params: { from: "phone", finishes: true }, headers: auth(:daniel), as: :json
        state = URI.decode_www_form(URI(page["url"]).query).to_h.fetch("state")

        get "/calendar/google/return", params: { code: "the-code", state: state }
        answer = response.location[/finish_code=[^&]+\z/]
        assert_redirected_to "/calendar/google/phone?#{answer}"
        follow_redirect!
        assert_response :ok
        assert_select "h1", "One more step"
        assert_select "a[href=?]", "com.app.hicoach://app/settings/calendar?#{answer}", text: "Open HiCoach"
        assert_select "meta[http-equiv=refresh][content=?]", "0;url=com.app.hicoach://app/settings/calendar?#{answer}"
        assert_empty daniel.calendar_connections.readable

        travel 16.minutes
        get "/calendar/google/return", params: { code: "the-code", state: state }
        assert_redirected_to "/calendar/google/phone?calendar=expired"
      end
    end
  end

  test "the page that opens the phone app passes on only results it knows" do
    get "/calendar/google/phone", params: { calendar: "https://elsewhere.example" }
    assert_response :ok
    assert_select "h1", "Google Calendar isn't connected"
    assert_select "a[href=?]", "com.app.hicoach://app/settings/calendar?calendar=unavailable"
  end

  test "saying no, unticking a box, an old or wrong link, or Google not answering: nothing is connected" do
    with_google_calendar do |google|
      travel_to(now) do
        state = connect
        daniel.calendar_connections.destroy_all

        get "/calendar/google/return", params: { error: "access_denied", state: state }
        assert_redirected_to back_to_app("cancelled")

        google.scopes = GoogleCalendar::SCOPES.first(2)
        assert_equal "not_allowed", come_back(state)
        assert_equal 1, google.revoked.size
        google.scopes = GoogleCalendar::SCOPES

        get "/calendar/google/return", params: { code: "c", state: "not-ours" }
        assert_redirected_to back_to_app("expired")

        assert_equal "unavailable", come_back(state, code: "expired")
        google.down = true
        assert_equal "unavailable", come_back(state)
        assert_empty daniel.calendar_connections.reload
      end
      travel_to(now + 32.minutes) do
        state = GoogleCalendar.state_for(daniel)
        travel 16.minutes
        get "/calendar/google/return", params: { code: "c", state: state }
        assert_redirected_to back_to_app("expired")
      end
    end
  end

  test "every 15 minutes busy times are read again; Google not answering leaves them as they were" do
    with_google_calendar do |google|
      google.busy_times = { MAIN => [ span("2026-12-14 10:00", "2026-12-14 11:00") ] }
      travel_to(now) { connect }

      google.busy_times = { MAIN => [ span("2026-12-15 10:00", "2026-12-15 11:00") ] }
      # The lessons are written by CalendarEventsJob alone, so two runs never write one twice.
      assert_enqueued_with(job: CalendarEventsJob, args: [ daniel.calendar_connections.sole.id ]) { CalendarBusyJob.perform_now(now: now + 15.minutes) }
      assert_equal [ [ t("2026-12-15 10:00"), t("2026-12-15 11:00") ] ], busy

      google.down = true
      CalendarBusyJob.perform_now(now: now + 2.hours)
      assert_equal [ [ t("2026-12-15 10:00"), t("2026-12-15 11:00") ] ], busy
      assert_equal now + 15.minutes, daniel.calendar_connections.sole.busy_read_at
    end
  end

  test "a morning without Google Calendar: staff are told once, after an hour, and the busy times are right again when it answers" do
    with_google_calendar do |google|
      travel_to(now) { connect }
      google.down = true
      told = 1.upto(24).select do |quarter|
        at = now + (quarter * 15).minutes
        travel_to(at) { capture_error_reports(GoogleCalendar::Unavailable) { CalendarBusyJob.perform_now } }.any?
      end
      assert_equal [ 5 ], told

      google.down = false
      google.busy_times = { MAIN => [ span("2026-12-15 10:00", "2026-12-15 11:00") ] }
      travel_to(now + 7.hours) { CalendarBusyJob.perform_now }
      assert_equal [ [ t("2026-12-15 10:00"), t("2026-12-15 11:00") ] ], busy
      assert_nil JobRun.finished_at("told_down_google_calendar")
    end
  end

  test "a fault with one calendar is reported to staff, and the next one is read all the same" do
    with_google_calendar do
      travel_to(now) { connect }
      first = daniel.calendar_connections.sole
      other = first.dup.tap { _1.update!(user: coach_profiles(:mei).user) }
      read = GoogleCalendar::BusyTimes.method(:new)
      failing = ->(connection, **with) { connection == first ? raise(KeyError) : read.call(connection, **with) }

      GoogleCalendar::BusyTimes.stub(:new, failing) do
        assert_enqueued_with(job: CalendarEventsJob, args: [ other.id ]) do
          reports = capture_error_reports(KeyError) { CalendarBusyJob.perform_now(now: now + 15.minutes) }
          assert_equal [ "CalendarConnection #{first.id}" ], reports.map { _1.context[:calendar_not_brought_up_to_date] }
        end
      end
    end
  end

  test "with Google slow a round ends before the next is due, and the next one begins with the calendars it left out" do
    with_google_calendar do
      travel_to(now) { connect }
      first = daniel.calendar_connections.sole
      other = first.dup.tap { _1.update!(user: coach_profiles(:mei).user, busy_read_at: now + 1.minute) }
      asked = []
      slow = lambda do |connection, **|
        asked << connection.id
        assert_operator GoogleCalendar.seconds_left, :<=, 60
        travel 11.minutes
        connection.update!(busy_read_at: Time.current)
        -> { }
      end

      travel_to(now + 15.minutes)
      GoogleCalendar::BusyTimes.stub(:new, slow) { CalendarBusyJob.perform_now }
      assert_equal [ first.id ], asked

      GoogleCalendar::BusyTimes.stub(:new, slow) { CalendarBusyJob.perform_now }
      assert_equal [ first.id, other.id ], asked
    end
  end

  test "a switched-off account's calendar isn't read until it is on again, and its cancelled lessons still leave it" do
    with_google_calendar do |google|
      google.busy_times = { MAIN => [ span("2026-12-14 10:00", "2026-12-14 11:00") ] }
      travel_to(now) { connect }
      connection = daniel.calendar_connections.sole
      CalendarEventsJob.perform_now(connection.id, now: now)
      assert connection.calendar_events.exists?
      StaffMember.create!(email: "nina@hicoach.app", user: users(:nina))

      travel_to(now + 5.minutes) { Admin::AccountSwitches.off(daniel, reason: "Asked to look into it", by: users(:nina), now: now + 5.minutes) }
      google.busy_times = { MAIN => [ span("2026-12-15 10:00", "2026-12-15 11:00") ] }
      asked = google.questions.size
      connection.update!(busy_read_at: now)

      assert_enqueued_with(job: CalendarEventsJob, args: [ connection.id ]) { CalendarBusyJob.perform_now(now: now + 15.minutes) }
      GoogleCalendar::BusyNow.read(daniel, now: now + 15.minutes)
      assert_equal asked, google.questions.size
      assert_equal [ [ t("2026-12-14 10:00"), t("2026-12-14 11:00") ] ], busy, "what was read before stays"

      # The cancelled lessons are taken out of the HiCoach calendar, and then nothing asks Google any more.
      CalendarEventsJob.perform_now(connection.id, now: now + 15.minutes)
      assert_empty connection.calendar_events.reload
      assert_no_enqueued_jobs(only: CalendarEventsJob) { CalendarBusyJob.perform_now(now: now + 30.minutes) }

      travel_to(now + 1.hour) do
        assert_enqueued_with(job: CalendarBusyJob, args: [ { user_id: daniel.id } ]) { Admin::AccountSwitches.on(daniel, by: users(:nina), now: now + 1.hour) }
        CalendarBusyJob.perform_now(user_id: daniel.id)
      end
      assert_equal [ [ t("2026-12-15 10:00"), t("2026-12-15 11:00") ] ], busy
    end
  end

  test "Google stops HiCoach's access: busy times stop blocking, and the screen asks to connect again" do
    with_google_calendar do |google|
      google.busy_times = { MAIN => [ span("2026-12-14 10:00", "2026-12-14 11:00") ] }
      travel_to(now) { connect }
      google.lost = true

      # The token held lasts an hour; after that a new one is asked for, and Google refuses.
      CalendarBusyJob.perform_now(now: now + 2.hours)
      connection = daniel.calendar_connections.sole
      assert_equal now + 2.hours, connection.access_lost_at
      assert_nil connection.refresh_token
      assert_empty busy
      told = -> { Notification.where(user: daniel, kind: "calendar_access_lost") }
      assert_equal [ "coach", "Google Calendar is disconnected",
                     "Google stopped HiCoach's access. Busy times there no longer block bookings, and new lessons don't go into it. Connect it again to fix this." ],
                   told.call.sole.then { [ _1.side, _1.title, _1.body ] }
      assert_equal "/settings/calendar", Push::Words.for(told.call.sole).address
      CalendarBusyJob.perform_now(now: now + 135.minutes)
      assert_equal 1, told.call.count

      get "/api/v1/coach/calendar", headers: auth(:daniel)
      assert_equal [ true, true ], [ page["connected"], page["access_lost"] ]
      assert_empty CalendarConnection.readable.where(user: daniel)

      google.lost = false
      travel_to(now + 3.hours) { connect }
      assert_equal "connected", @result
      assert_not daniel.calendar_connections.sole.access_lost?

      # Lost again after connecting again: told again.
      google.lost = true
      CalendarBusyJob.perform_now(now: now + 6.hours)
      assert_equal 2, told.call.count
    end
  end

  test "disconnecting a calendar Google has already ended access to tells nobody" do
    with_google_calendar do |google|
      travel_to(now) { connect }
      CalendarEventsJob.perform_now(daniel.calendar_connections.sole.id, now: now)
      google.lost = true
      GoogleCalendar::Disconnect.new(daniel).call(now: now + 2.hours)
      assert_empty daniel.calendar_connections
      assert_empty Notification.where(kind: "calendar_access_lost")
    end
  end

  test "disconnecting gives up the access at Google, and busy times stop blocking" do
    with_google_calendar do |google|
      google.busy_times = { MAIN => [ span("2026-12-14 10:00", "2026-12-14 11:00") ] }
      travel_to(now) { connect }
      refresh = daniel.calendar_connections.sole.refresh_token

      delete "/api/v1/coach/calendar", headers: auth(:daniel)
      assert_response :ok
      assert_equal [ true, false ], [ page["available"], page["connected"] ]
      assert_equal [ "Google Calendar disconnected.", false ], page.values_at("notice", "lessons_left")
      assert_equal [ refresh ], google.revoked
      assert_empty daniel.calendar_busy_blocks
    end
  end

  test "busy times are read every 15 minutes" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))
    # Minutes 7, 22, 37 and 52: apart from the other timed jobs (test/jobs/recurring_schedule_test.rb).
    assert_equal({ "class" => "CalendarBusyJob", "queue" => "default", "schedule" => "7-59/15 * * * *" },
                 config.dig("production", "calendar_busy_times"))
  end

  test "only coaches have a calendar screen" do
    get "/api/v1/coach/calendar", headers: auth(:lisa)
    assert_response :forbidden
  end
end
