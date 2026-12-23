module PhoneCalendars
  # Stands in for Google's client (GoogleCalendar.client) when GoogleCalendar::WriteLessons brings an
  # iPhone's HiCoach calendar up to date (PhoneCalendars.sync), so Google Calendar and Apple Calendar
  # keep the same rules. It answers with the events the phone sent (events, event), and what would be
  # written at Google becomes the answer to the phone: insert_event and update_event add to put,
  # delete_event to remove, create_calendar sets make_calendar. With calendar_found false every event
  # call raises CalendarGone, as Google does for a deleted calendar, until WriteLessons makes it again.
  #
  # An event HiCoach told the phone to write but hasn't seen there as written (its row is unseen) is
  # shown to WriteLessons as written, and put again in the answer: a phone that failed half-way is
  # never taken for a coach who deleted or moved an event, nor for a student who deleted one. The app
  # syncs again as soon as it has written an answer with events in put, which clears unseen.
  # shortcut: an event the person deletes or changes in the seconds between those two syncs is put
  # back as HiCoach wrote it, with no notice; keep the second sync right after the first.
  class Phone
    # The connection's hicoach_calendar_id: the phone has one HiCoach calendar.
    CALENDAR = "iphone".freeze

    # An event as the phone sent it. Apple's Calendar may give text back with other line endings or
    # trailing spaces, so its words are compared with those tidied, on both sides; Google's
    # comparison is unchanged.
    class Event < GoogleCalendar::Event
      TEXTS = %w[summary location description].freeze

      def self.tidy(text) = text&.gsub(/\r\n?/, "\n")&.rstrip

      def self.from_phone(**fields) = new(**fields.merge(TEXTS.to_h { [ _1.to_sym, tidy(fields[_1.to_sym]) ] }))

      def same_as?(written) = super(written.merge(TEXTS.to_h { [ _1, self.class.tidy(written[_1]) ] }))
    end

    # events: { key => Event } as the phone sent them.
    def initialize(connection, calendar_found:, events:)
      @connection = connection
      @calendar = calendar_found
      @make_calendar = false
      @unseen = rows.where(unseen: true).to_h { [ _1.google_event_id, _1.written ] }
      @retry = @unseen.reject { |key, written| events[key]&.same_as?(written) }.keys
      @shown = events.merge(@retry.to_h { [ _1, event_from(_1, @unseen[_1]) ] })
      @put = {}
      @remove = []
    end

    # The phone is asked to make its calendar again whenever the server knows of none.
    def calendars(_token) = []

    # shortcut: make_calendar is answered by the sync that makes the calendar only; if that answer is
    # lost while the phone kept an old HiCoach calendar (calendar_found true), events of an earlier
    # connection stay in it. Have the phone send its calendar's own id if that is ever seen.
    def create_calendar(_token, name:, description:)
      # The phone starts a new, empty HiCoach calendar, so nothing it sent before counts.
      @calendar = true
      @make_calendar = true
      @shown = {}
      @retry = []
      CALENDAR
    end

    def show_calendar(_token, _id) = nil

    def events(_token, _calendar_id, from:, to:)
      gone!
      @shown.values
    end

    def event(_token, _calendar_id, key)
      gone!
      @shown[key]
    end

    def insert_event(_token, _calendar_id, draft)
      gone!
      key = key_for(draft)
      @put[key] = draft.written
      key
    end

    def update_event(_token, _calendar_id, key, draft)
      gone!
      @put[key] = draft.written
      nil
    end

    def delete_event(_token, _calendar_id, key)
      gone!
      @put.delete(key)
      @remove << key
      nil
    end

    # What the phone writes, with the unseen events it still hasn't got, for the connection's events
    # as WriteLessons left them. Each event put is unseen until a sync shows it on the phone as written.
    # The rows are read again: WriteLessons has its own copies, and destroys the ones it takes away.
    def answer
      written = rows.pluck(:google_event_id, :written).to_h
      @retry.each { @put[_1] ||= written[_1] if written.key?(_1) }
      @put.except!(*@remove)
      rows.update_all(unseen: false)
      rows.where(google_event_id: @put.keys).update_all(unseen: true)
      put = @put.sort_by { |key, written| [ written["starts_at"], key ] }.map { |key, written| entry(key, written) }
      { make_calendar: @make_calendar, put: put, remove: @remove.uniq.sort }
    end

    private

    def rows = CalendarEvent.where(calendar_connection: @connection)

    def gone! = (raise GoogleCalendar::CalendarGone, "no HiCoach calendar on the iPhone" unless @calendar)

    # The same key for the same lesson or class in this connection, so a request sent twice gets the
    # same answer. It says nothing on its own: the lesson's link is in the notes anyway.
    def key_for(draft) = Digest::SHA256.hexdigest([ @connection.id, *draft.key ].join(":")).first(32)

    def event_from(key, written)
      GoogleCalendar::Event.new(id: key, status: "confirmed", summary: written["summary"], location: written["location"],
                                description: written["description"], starts_at: Time.iso8601(written["starts_at"]),
                                ends_at: Time.iso8601(written["ends_at"]))
    end

    def entry(key, written)
      { key: key, title: written["summary"], location: written["location"], notes: written["description"],
        starts_at: Time.iso8601(written["starts_at"]).in_time_zone.iso8601, ends_at: Time.iso8601(written["ends_at"]).in_time_zone.iso8601 }
    end
  end
end
