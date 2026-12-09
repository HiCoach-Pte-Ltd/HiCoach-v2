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
                       main: item["primary"] == true)
        end
        page = answer["nextPageToken"]
        break if page.blank?
      end
      found
    end

    def busy(access_token, ids:, from:, to:)
      body = { timeMin: from.utc.iso8601, timeMax: to.utc.iso8601, items: ids.map { { id: _1 } } }
      answer = api(Net::HTTP::Post, "/freeBusy", access_token, body)
      answer.fetch("calendars", {}).values.flat_map do |calendar|
        calendar.fetch("busy", []).map { Span.new(starts_at: Time.iso8601(_1.fetch("start")), ends_at: Time.iso8601(_1.fetch("end"))) }
      end
    end

    private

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

      raise Unavailable, "Google answered #{status}"
    rescue JSON::ParserError
      raise Unavailable, "Google's answer couldn't be read (#{status})"
    end

    def send_request(request)
      uri = request.uri
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 20) { _1.request(request) }
    rescue Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError => e
      raise Unavailable, "Google couldn't be reached (#{e.class})"
    end
  end
end
