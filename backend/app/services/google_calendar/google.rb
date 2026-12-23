require "net/http"

module GoogleCalendar
  # Google's sign-in (OAuth 2.0 for web servers) and the Calendar API, read 9 Dec 2026:
  # https://developers.google.com/identity/protocols/oauth2/web-server and
  # https://developers.google.com/workspace/calendar/api/v3/reference
  class Google
    AUTH = "https://accounts.google.com/o/oauth2/v2/auth".freeze
    TOKEN = "https://oauth2.googleapis.com/token".freeze
    REVOKE = "https://oauth2.googleapis.com/revoke".freeze
    API = "https://www.googleapis.com/calendar/v3".freeze
    ZONE = "Asia/Singapore".freeze
    # How many seconds one answer may take (GoogleCalendar.within can leave less).
    LONGEST = 20

    # Google answers 404 or 410 for an event (or calendar) it doesn't have.
    class Gone < StandardError; end

    # http: what sends a request and returns the response (tests pass their own).
    def initialize(client_id:, client_secret:, http: nil)
      @client_id = client_id
      @client_secret = client_secret
      @http = http || method(:send_request)
    end

    # access_type offline: a refresh token, so busy times can be read while the coach is away.
    # prompt consent: Google asks every time, so a coach connecting again gets a new refresh token.
    def auth_url(state:, redirect_uri:)
      query = { client_id: @client_id, redirect_uri: redirect_uri, response_type: "code", scope: SCOPES.join(" "),
                access_type: "offline", prompt: "consent", state: state }
      "#{AUTH}?#{URI.encode_www_form(query)}"
    end

    def exchange(code:, redirect_uri:)
      tokens(form(TOKEN, code: code, client_id: @client_id, client_secret: @client_secret, redirect_uri: redirect_uri,
                         grant_type: "authorization_code"))
    end

    def refresh(refresh_token)
      tokens(form(TOKEN, refresh_token: refresh_token, client_id: @client_id, client_secret: @client_secret,
                         grant_type: "refresh_token"))
    end

    def revoke(token)
      form(REVOKE, token: token)
      nil
    end

    # Only calendars the coach can at least see busy times in, one page of Google's list after another.
    def calendars(access_token)
      found = []
      page = nil
      loop do
        query = { minAccessRole: "freeBusyReader", maxResults: 250, pageToken: page }.compact
        answer = api(Net::HTTP::Get, "/users/me/calendarList?#{URI.encode_www_form(query)}", access_token)
        found += answer.fetch("items", []).map do |item|
          Calendar.new(id: item.fetch("id"), name: (item["summaryOverride"].presence || item["summary"]).to_s,
                       main: item["primary"] == true,
                       hicoach: item["summary"] == WriteLessons::NAME && item["description"] == WriteLessons::ABOUT)
        end
        page = answer["nextPageToken"]
        break if page.blank?
      end
      found
    end

    def busy(access_token, ids:, from:, to:)
      body = { timeMin: from.utc.iso8601, timeMax: to.utc.iso8601, items: ids.map { { id: _1 } } }
      answer = api(Net::HTTP::Post, "/freeBusy", access_token, body)
      # Google can answer for the rest and fail for one calendar: its times aren't known, which is not the
      # same as free. A calendar the person no longer has ("notFound") has none.
      calendars = answer.fetch("calendars", {}).values
      failed = calendars.flat_map { _1.fetch("errors", []) }.map { _1["reason"] } - [ "notFound" ]
      raise Unavailable, "Google couldn't read a calendar (#{failed.first})" if failed.any?

      calendars.flat_map do |calendar|
        calendar.fetch("busy", []).map { Span.new(starts_at: Time.iso8601(_1.fetch("start")), ends_at: Time.iso8601(_1.fetch("end"))) }
      end
    end

    def create_calendar(access_token, name:, description:)
      api(Net::HTTP::Post, "/calendars", access_token, summary: name, description: description, timeZone: ZONE).fetch("id")
    end

    def show_calendar(access_token, id)
      api(Net::HTTP::Patch, "/users/me/calendarList/#{part(id)}", access_token, selected: true, hidden: false)
      nil
    end

    def events(access_token, calendar_id, from:, to:)
      found = []
      page = nil
      loop do
        query = { timeMin: from.utc.iso8601, timeMax: to.utc.iso8601, showDeleted: true, singleEvents: true,
                  maxResults: 2500, pageToken: page }.compact
        answer = calendar_api(Net::HTTP::Get, "/calendars/#{part(calendar_id)}/events?#{URI.encode_www_form(query)}", access_token)
        found += answer.fetch("items", []).map { event_from(_1) }
        page = answer["nextPageToken"]
        break if page.blank?
      end
      found
    end

    def event(access_token, calendar_id, id)
      event_from(calendar_api(Net::HTTP::Get, "/calendars/#{part(calendar_id)}/events/#{part(id)}", access_token))
    rescue Gone
      nil
    end

    def insert_event(access_token, calendar_id, draft)
      calendar_api(Net::HTTP::Post, "/calendars/#{part(calendar_id)}/events", access_token, event_body(draft)).fetch("id")
    end

    # A deleted event can't be changed back; the caller writes a new one instead.
    def update_event(access_token, calendar_id, id, draft)
      calendar_api(Net::HTTP::Patch, "/calendars/#{part(calendar_id)}/events/#{part(id)}", access_token, event_body(draft))
      nil
    end

    def delete_event(access_token, calendar_id, id)
      calendar_api(Net::HTTP::Delete, "/calendars/#{part(calendar_id)}/events/#{part(id)}", access_token)
      nil
    rescue Gone
      nil
    end

    private

    # An event call: when the event isn't there, Gone; when HiCoach's calendar itself isn't, CalendarGone.
    def calendar_api(verb, path, access_token, body = nil)
      api(verb, path, access_token, body)
    rescue Gone
      # One event that isn't there is the caller's to handle; for the list, or a new event, it is the calendar.
      raise if path.match?(%r{/events/[^?]})

      raise CalendarGone, "HiCoach's calendar is gone"
    end

    def part(id) = ERB::Util.url_encode(id)

    def event_body(draft)
      { summary: draft.summary, location: draft.location, description: draft.description, status: "confirmed",
        start: { dateTime: draft.starts_at.in_time_zone(ZONE).iso8601, timeZone: ZONE },
        end: { dateTime: draft.ends_at.in_time_zone(ZONE).iso8601, timeZone: ZONE },
        extendedProperties: { private: { hicoach: draft.key.join(":") } } }
    end

    def event_from(item)
      Event.new(id: item.fetch("id"), status: item["status"], summary: item["summary"], location: item["location"],
                description: item["description"], starts_at: time(item["start"]), ends_at: time(item["end"]),
                key: item.dig("extendedProperties", "private", "hicoach"),
                repeats: item["recurrence"].present?, repeat_of: item["recurringEventId"])
    end

    def time(field)
      text = field && (field["dateTime"] || field["date"])
      text && Time.iso8601(text.include?("T") ? text : "#{text}T00:00:00+08:00")
    end

    def tokens(answer)
      Tokens.new(access_token: answer.fetch("access_token"), refresh_token: answer["refresh_token"],
                 expires_at: Time.current + answer.fetch("expires_in", 3600).to_i.seconds,
                 scopes: answer["scope"].to_s.split)
    end

    def form(url, **fields)
      request = Net::HTTP::Post.new(URI(url))
      request.set_form_data(fields)
      parse(@http.call(request), sign_in: true)
    end

    def api(verb, path, access_token, body = nil)
      request = verb.new(URI("#{API}#{path}"))
      request["Authorization"] = "Bearer #{access_token}"
      if body
        request["Content-Type"] = "application/json"
        request.body = body.to_json
      end
      parse(@http.call(request), sign_in: false)
    end

    # Google's sign-in says invalid_grant when a refresh token no longer works; the API says 401
    # when an access token doesn't. Anything else that isn't a success is Google being unavailable.
    def parse(response, sign_in:)
      status = response.code.to_i
      answer = response.body.to_s.empty? ? {} : JSON.parse(response.body)
      return answer if status.between?(200, 299)

      lost = sign_in ? answer["error"] == "invalid_grant" : status == 401
      raise AccessLost, "Google refused HiCoach's access (#{status})" if lost
      raise Gone, "Google has no such thing (#{status})" if !sign_in && [ 404, 410 ].include?(status)

      raise Unavailable, "Google answered #{status}"
    rescue JSON::ParserError
      raise Unavailable, "Google's answer couldn't be read (#{status})"
    end

    def send_request(request)
      uri = request.uri
      left = GoogleCalendar.seconds_left || LONGEST
      raise Unavailable, "Google took too long" unless left.positive?

      # Net::HTTP would ask a second time by itself after a timeout, and take twice as long.
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: [ 5, left ].min, read_timeout: [ LONGEST, left ].min,
                                          max_retries: 0) { _1.request(request) }
    rescue Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError => e
      raise Unavailable, "Google couldn't be reached (#{e.class})"
    end
  end
end
