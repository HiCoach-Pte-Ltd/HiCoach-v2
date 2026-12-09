require "test_helper"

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
end
