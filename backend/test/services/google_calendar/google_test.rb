require "test_helper"
require "minitest/mock"

# What HiCoach sends Google and how it reads the answers. No request leaves the test: http is a list
# of prepared answers.
class GoogleCalendarGoogleTest < ActiveSupport::TestCase
  setup do
    @requests = []
    @replies = []
    @google = GoogleCalendar::Google.new(client_id: "the-client", client_secret: "the-secret", http: method(:answer))
  end

  def answer(request)
    @requests << request
    @replies.shift || flunk("a request nobody expected: #{request.path}")
  end

  def reply(code, body)
    response = Net::HTTPResponse::CODE_TO_OBJ.fetch(code.to_s).new("1.1", code.to_s, "")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, body.is_a?(String) ? body : body.to_json)
    response
  end

  def form(index) = URI.decode_www_form(@requests.fetch(index).body).to_h

  test "Google's page asks for the calendar list, busy times and HiCoach's own calendars, and a refresh token" do
    url = URI(@google.auth_url(state: "the-state", redirect_uri: "https://hicoach.app/calendar/google/return"))
    query = URI.decode_www_form(url.query).to_h
    assert_equal "accounts.google.com", url.host
    assert_equal({ "client_id" => "the-client", "redirect_uri" => "https://hicoach.app/calendar/google/return",
                   "response_type" => "code", "access_type" => "offline", "prompt" => "consent", "state" => "the-state" },
                 query.except("scope"))
    assert_equal %w[https://www.googleapis.com/auth/calendar.calendarlist.readonly https://www.googleapis.com/auth/calendar.freebusy
                    https://www.googleapis.com/auth/calendar.app.created], query["scope"].split
  end

  test "the code is traded for tokens, with what the coach allowed" do
    @replies.push(reply(200, access_token: "acc", refresh_token: "ref", expires_in: 3599, scope: "a b"))
    travel_to(t("2026-12-12 08:45")) do
      tokens = @google.exchange(code: "the-code", redirect_uri: "https://hicoach.app/calendar/google/return")
      assert_equal [ "acc", "ref", t("2026-12-12 08:45") + 3599.seconds, %w[a b] ],
                   [ tokens.access_token, tokens.refresh_token, tokens.expires_at, tokens.scopes ]
    end
    assert_equal "oauth2.googleapis.com", @requests[0].uri.host
    assert_equal({ "code" => "the-code", "client_id" => "the-client", "client_secret" => "the-secret",
                   "redirect_uri" => "https://hicoach.app/calendar/google/return", "grant_type" => "authorization_code" }, form(0))
  end

  test "a refresh token Google no longer takes means access is lost; anything else is Google being unavailable" do
    @replies.push(reply(400, error: "invalid_grant"), reply(500, "oops"), reply(503, error: "backendError"))
    assert_raises(GoogleCalendar::AccessLost) { @google.refresh("ref") }
    assert_equal "refresh_token", form(0)["grant_type"]
    assert_raises(GoogleCalendar::Unavailable) { @google.refresh("ref") }
    assert_raises(GoogleCalendar::Unavailable) { @google.refresh("ref") }
  end

  test "the calendar list is read page by page, with the name the coach gave each calendar" do
    @replies.push(reply(200, items: [ { id: "me@gmail.example", summary: "Me", primary: true } ], nextPageToken: "p2"),
                  reply(200, items: [ { id: "fam@group.example", summary: "Family", summaryOverride: "Home" } ]))
    calendars = @google.calendars("acc")
    assert_equal [ [ "me@gmail.example", "Me", true ], [ "fam@group.example", "Home", false ] ], calendars.map { [ _1.id, _1.name, _1.main ] }
    assert_equal "Bearer acc", @requests[0]["Authorization"]
    assert_equal({ "minAccessRole" => "freeBusyReader", "maxResults" => "250" }, URI.decode_www_form(@requests[0].uri.query).to_h)
    assert_equal "p2", URI.decode_www_form(@requests[1].uri.query).to_h["pageToken"]
  end

  test "HiCoach's own calendar is made in Singapore time and switched to shown; it is known again by its name and description" do
    @replies.push(reply(200, id: "cal-1"), reply(200, {}),
                  reply(200, items: [ { id: "cal-1", summary: "HiCoach", description: GoogleCalendar::WriteLessons::ABOUT },
                                      { id: "x@group.example", summary: "HiCoach" } ]))
    assert_equal "cal-1", @google.create_calendar("acc", name: "HiCoach", description: "About")
    assert_equal({ "summary" => "HiCoach", "description" => "About", "timeZone" => "Asia/Singapore" }, JSON.parse(@requests[0].body))
    @google.show_calendar("acc", "cal-1")
    assert_equal [ "PATCH", "/calendar/v3/users/me/calendarList/cal-1" ], [ @requests[1].method, @requests[1].path ]
    assert_equal({ "selected" => true, "hidden" => false }, JSON.parse(@requests[1].body))
    assert_equal [ true, false ], @google.calendars("acc").map(&:hicoach)
  end

  test "an event is written with its place, times in Singapore time, and HiCoach's key; deleted ones are listed too" do
    draft = GoogleCalendar::Events::Draft.new(key: [ "Lesson", "l-1" ], summary: "[HiCoach] Tennis Lesson with Marcus", location: "Farrer Park",
                                              description: "Booked with HiCoach.", starts_at: t("2026-12-12 09:00"), ends_at: t("2026-12-12 10:00"))
    @replies.push(reply(200, id: "ev-1"),
                  reply(200, items: [ { id: "ev-1", status: "cancelled", summary: "x", start: { dateTime: "2026-12-12T09:00:00+08:00" },
                                        end: { dateTime: "2026-12-12T10:00:00+08:00" } } ]))
    assert_equal "ev-1", @google.insert_event("acc", "cal@group.example", draft)
    assert_equal "/calendar/v3/calendars/cal%40group.example/events", @requests[0].path
    assert_equal({ "summary" => "[HiCoach] Tennis Lesson with Marcus", "location" => "Farrer Park", "description" => "Booked with HiCoach.",
                   "status" => "confirmed", "start" => { "dateTime" => "2026-12-12T09:00:00+08:00", "timeZone" => "Asia/Singapore" },
                   "end" => { "dateTime" => "2026-12-12T10:00:00+08:00", "timeZone" => "Asia/Singapore" },
                   "extendedProperties" => { "private" => { "hicoach" => "Lesson:l-1" } } }, JSON.parse(@requests[0].body))

    event = @google.events("acc", "cal@group.example", from: t("2026-12-12 00:00"), to: t("2026-12-13 00:00")).sole
    assert_equal [ "ev-1", "cancelled", t("2026-12-12 09:00") ], [ event.id, event.status, event.starts_at ]
    assert_equal "true", URI.decode_www_form(@requests[1].uri.query).to_h["showDeleted"]
  end

  test "an event the person made repeat is known as one, and so is a day of it" do
    day = { start: { dateTime: "2026-12-12T09:00:00+08:00" }, end: { dateTime: "2026-12-12T10:00:00+08:00" }, status: "confirmed" }
    @replies.push(reply(200, day.merge(id: "e1", recurrence: [ "RRULE:FREQ=WEEKLY" ])), reply(200, items: [ day.merge(id: "e1_2", recurringEventId: "e1") ]))
    assert @google.event("acc", "cal", "e1").repeats
    listed = @google.events("acc", "cal", from: t("2026-12-12 00:00"), to: t("2026-12-13 00:00")).sole
    assert_equal [ false, "e1" ], [ listed.repeats, listed.repeat_of ]
  end

  test "an event Google no longer has is nil, or nothing to delete; a calendar it no longer has is CalendarGone" do
    @replies.push(reply(404, error: { code: 404 }), reply(410, error: { code: 410 }), reply(404, error: { code: 404 }))
    assert_nil @google.event("acc", "cal", "ev-1")
    assert_nil @google.delete_event("acc", "cal", "ev-1")
    assert_raises(GoogleCalendar::CalendarGone) { @google.events("acc", "cal", from: t("2026-12-12 00:00"), to: t("2026-12-13 00:00")) }
  end

  test "busy times are only times, for the calendars asked about; a token Google refuses means access is lost" do
    @replies.push(reply(200, calendars: { "me@gmail.example" => { busy: [ { start: "2026-12-14T02:00:00Z", end: "2026-12-14T03:00:00Z" } ] } }),
                  reply(401, error: { code: 401 }))
    spans = @google.busy("acc", ids: [ "me@gmail.example" ], from: t("2026-12-12 08:00"), to: t("2026-12-19 08:00"))
    assert_equal [ [ t("2026-12-14 10:00"), t("2026-12-14 11:00") ] ], spans.map { [ _1.starts_at, _1.ends_at ] }
    assert_equal "/calendar/v3/freeBusy", @requests[0].path
    assert_equal({ "timeMin" => "2026-12-12T00:00:00Z", "timeMax" => "2026-12-19T00:00:00Z", "items" => [ { "id" => "me@gmail.example" } ] },
                 JSON.parse(@requests[0].body))
    assert_raises(GoogleCalendar::AccessLost) { @google.busy("acc", ids: [ "x" ], from: t("2026-12-12 08:00"), to: t("2026-12-13 08:00")) }
  end

  test "a calendar Google can't read just now isn't taken as free; one the person no longer has is" do
    ask = -> { @google.busy("acc", ids: %w[main old], from: t("2026-12-12 08:00"), to: t("2026-12-19 08:00")) }
    busy = { busy: [ { start: "2026-12-14T02:00:00Z", end: "2026-12-14T03:00:00Z" } ] }
    @replies.push(reply(200, calendars: { "main" => { errors: [ { domain: "global", reason: "internalError" } ], busy: [] }, "old" => busy }),
                  reply(200, calendars: { "main" => busy, "old" => { errors: [ { domain: "global", reason: "notFound" } ], busy: [] } }))
    assert_raises(GoogleCalendar::Unavailable) { ask.call }
    assert_equal [ t("2026-12-14 10:00") ], ask.call.map(&:starts_at)
  end

  test "with someone waiting, Google has only so long for everything asked" do
    google = GoogleCalendar::Google.new(client_id: "the-client", client_secret: "the-secret")
    waits = []
    ask = -> { google.busy("acc", ids: [ "main" ], from: t("2026-12-12 08:00"), to: t("2026-12-19 08:00")) }
    Net::HTTP.stub(:start, ->(*, **options) { waits << options.values_at(:open_timeout, :read_timeout, :max_retries); raise Net::ReadTimeout }) do
      assert_raises(GoogleCalendar::Unavailable) { GoogleCalendar.within(3) { ask.call } }
      assert_raises(GoogleCalendar::Unavailable) { GoogleCalendar.within(0) { ask.call } }
      assert_raises(GoogleCalendar::Unavailable) { ask.call }
    end
    assert_equal 2, waits.size, "out of time, Google isn't asked at all"
    assert_operator waits.first.first(2).max, :<=, 3
    assert_equal [ 5, 20, 0 ], waits.last, "Net::HTTP doesn't ask again by itself, which would take twice as long"
  end
end
