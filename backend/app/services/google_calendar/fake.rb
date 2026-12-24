module GoogleCalendar
  # Stands in for Google in tests. The coach's account is daniel.reyes@gmail.example with two
  # calendars; busy_times: calendar id -> [Span]. Calendars HiCoach makes keep their events in
  # made: calendar id -> { event id -> Event }.
  class Fake
    MAIN = "daniel.reyes@gmail.example".freeze

    # down: nothing answers. lost: Google no longer lets HiCoach in. scopes: what the coach allows.
    attr_accessor :down, :lost, :scopes, :calendar_list, :busy_times
    attr_reader :revoked, :questions, :made, :shown, :writes

    def initialize
      @down = false
      @lost = false
      @scopes = SCOPES
      @calendar_list = [ Calendar.new(id: MAIN, name: "Daniel Reyes", main: true),
                         Calendar.new(id: "family@group.calendar.example", name: "Family", main: false) ]
      @busy_times = {}
      @revoked = []
      @questions = []
      @made = {}
      @shown = []
      @writes = []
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
      reachable!
      calendar_list + made.keys.map { Calendar.new(id: _1, name: WriteLessons::NAME, main: false, hicoach: true) }
    end

    def busy(_access_token, ids:, from:, to:)
      reachable!
      @questions << { ids: ids, from: from, to: to }
      ids.flat_map { busy_times.fetch(_1, []) }.select { _1.ends_at > from && _1.starts_at < to }
    end

    def create_calendar(_access_token, name:, description:)
      reachable!
      id = "hicoach-#{@count += 1}@group.calendar.example"
      @made[id] = {}
      id
    end

    def show_calendar(_access_token, id)
      reachable!
      @shown << id
      nil
    end

    def events(_access_token, calendar_id, from:, to:)
      calendar(calendar_id).values.flat_map { _1.repeats ? days_of(calendar_id, _1) : [ _1 ] }.uniq(&:id)
                           .select { _1.ends_at > from && _1.starts_at < to }
    end

    def event(_access_token, calendar_id, id) = calendar(calendar_id)[id]

    def insert_event(_access_token, calendar_id, draft)
      id = "event-#{@count += 1}"
      calendar(calendar_id)[id] = from_draft(id, draft)
      @writes << [ :insert, draft.summary ]
      id
    end

    def update_event(_access_token, calendar_id, id, draft)
      calendar(calendar_id)[id] = from_draft(id, draft).with(repeats: calendar(calendar_id).fetch(id).repeats)
      @writes << [ :update, draft.summary ]
      nil
    end

    def delete_event(_access_token, calendar_id, id)
      day = events(nil, calendar_id, from: Time.at(0), to: 10.years.from_now).find { _1.id == id && _1.repeat_of }
      day ? calendar(calendar_id)[id] = day.with(status: "cancelled") : calendar(calendar_id).delete(id)
      @writes << [ :delete, id ]
      nil
    rescue CalendarGone
      nil
    end

    # What the coach does in Google Calendar.
    def coach_deletes(calendar_id, id) = (@made.fetch(calendar_id)[id] = @made.fetch(calendar_id)[id].with(status: "cancelled"))
    def coach_moves(calendar_id, id, by) = (@made.fetch(calendar_id)[id] = @made.fetch(calendar_id)[id].then { _1.with(starts_at: _1.starts_at + by, ends_at: _1.ends_at + by) })
    # It then happens every week, 3 times in all.
    def coach_repeats(calendar_id, id) = (@made.fetch(calendar_id)[id] = @made.fetch(calendar_id)[id].with(repeats: true))
    def coach_deletes_calendar(calendar_id) = @made.delete(calendar_id)

    # The events in a calendar HiCoach made, not deleted, by title.
    def titles(calendar_id) = @made.fetch(calendar_id).values.reject { _1.status == "cancelled" }.sort_by(&:starts_at).map(&:summary)

    private

    def calendar(id)
      reachable!
      @made[id] || raise(CalendarGone, "no calendar #{id}")
    end

    # A repeating event as Google lists it: each day of it, a day changed on its own as it now is.
    def days_of(calendar_id, event)
      Array.new(3) do |week|
        id = "#{event.id}_#{week}"
        @made[calendar_id][id] || event.with(id: id, repeats: false, repeat_of: event.id, starts_at: event.starts_at + week.weeks,
                                             ends_at: event.ends_at + week.weeks)
      end
    end

    def from_draft(id, draft)
      Event.new(id: id, status: "confirmed", summary: draft.summary, location: draft.location, description: draft.description,
                starts_at: draft.starts_at, ends_at: draft.ends_at, key: draft.key.join(":"))
    end

    def tokens(refresh:)
      Tokens.new(access_token: "access-#{@count += 1}", refresh_token: refresh, expires_at: Time.current + 1.hour, scopes: scopes)
    end

    def reachable!
      check!
      raise AccessLost, "removed" if lost
    end

    def check!
      raise Unavailable, "Google is down" if down
    end
  end
end
