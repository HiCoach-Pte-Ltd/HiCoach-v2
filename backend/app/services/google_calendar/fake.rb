module GoogleCalendar
  # Stands in for Google in tests. The coach's account is daniel.reyes@gmail.example with two
  # calendars; busy_times: calendar id -> [Span].
  class Fake
    MAIN = "daniel.reyes@gmail.example".freeze

    # down: nothing answers. lost: Google no longer lets HiCoach in. scopes: what the coach allows.
    attr_accessor :down, :lost, :scopes, :calendar_list, :busy_times
    attr_reader :revoked, :questions

    def initialize
      @down = false
      @lost = false
      @scopes = SCOPES
      @calendar_list = [ Calendar.new(id: MAIN, name: "Daniel Reyes", main: true),
                         Calendar.new(id: "family@group.calendar.example", name: "Family", main: false) ]
      @busy_times = {}
      @revoked = []
      @questions = []
      @count = 0
    end

    def auth_url(state:, redirect_uri:)
      "https://accounts.google.example/auth?#{URI.encode_www_form(state: state, redirect_uri: redirect_uri)}"
    end

    # The code "expired" is one Google no longer takes.
    def exchange(code:, redirect_uri:)
      check!
      raise Unavailable, "bad code" if code == "expired"

      tokens(refresh: "refresh-#{@count += 1}")
    end

    def refresh(_refresh_token)
      check!
      raise AccessLost, "removed" if lost

      tokens(refresh: nil)
    end

    def revoke(token)
      check!
      @revoked << token
      nil
    end

    def calendars(_access_token)
      check!
      raise AccessLost, "removed" if lost

      calendar_list
    end

    def busy(_access_token, ids:, from:, to:)
      check!
      raise AccessLost, "removed" if lost

      @questions << { ids: ids, from: from, to: to }
      ids.flat_map { busy_times.fetch(_1, []) }.select { _1.ends_at > from && _1.starts_at < to }
    end

    private

    def tokens(refresh:)
      Tokens.new(access_token: "access-#{@count += 1}", refresh_token: refresh, expires_at: Time.current + 1.hour, scopes: scopes)
    end

    def check!
      raise Unavailable, "Google is down" if down
    end
  end
end
