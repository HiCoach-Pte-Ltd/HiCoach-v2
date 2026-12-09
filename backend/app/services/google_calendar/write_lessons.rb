module GoogleCalendar
  # Brings the coach's "HiCoach" calendar at Google in line with their lessons and classes (Events),
  # making the calendar first when there is none (shown in Google Calendar straight away).
  #
  # The lesson is what counts, never the event (decided 9 Dec 2026): an event the coach deleted or
  # changed in Google Calendar is put back as the lesson says, and the coach is told in the app
  # (calendar_event_restored). An event HiCoach wrote is told from one the coach changed by
  # CalendarEvent#written. Cancelled lessons and classes lose their event; past ones keep theirs.
  class WriteLessons
    NAME = "HiCoach".freeze
    # How HiCoach knows its own calendar again when a coach connects the same account again.
    ABOUT = "Lessons booked with HiCoach. HiCoach keeps this calendar up to date.".freeze

    def initialize(connection, now:)
      @connection = connection
      @now = now
      @client = GoogleCalendar.client
    end

    def call
      return unless @connection.user.coach_profile

      @token = Access.new(@connection, now: @now).token
      write
    rescue CalendarGone
      # The coach deleted the whole calendar: it is made again, with every event, and nobody is told.
      CalendarEvent.where(calendar_connection: @connection).delete_all
      @connection.calendar_events.reset
      @connection.update!(hicoach_calendar_id: nil)
      write
    end

    private

    def write
      calendar_id = hicoach_calendar
      drafts = Events.new(@connection.user.coach_profile, from: @now, to: @now + WEEKS_AHEAD.weeks).call
      rows = @connection.calendar_events.to_a.index_by(&:key)
      found = rows.empty? ? {} : @client.events(@token, calendar_id, from: @now - 1.day, to: @now + (WEEKS_AHEAD + 1).weeks).index_by(&:id)
      drafts.each_value { put(calendar_id, _1, rows[_1.key], found) }
      (rows.keys - drafts.keys).each { take_away(calendar_id, rows[_1]) }
    end

    def hicoach_calendar
      return @connection.hicoach_calendar_id if @connection.hicoach_calendar_id.present?

      id = @client.create_calendar(@token, name: NAME, description: ABOUT)
      @client.show_calendar(@token, id)
      @connection.update!(hicoach_calendar_id: id)
      id
    end

    def put(calendar_id, draft, row, found)
      return CalendarEvent.create!(calendar_connection: @connection, record_type: draft.key.first, record_id: draft.key.last,
                                   google_event_id: @client.insert_event(@token, calendar_id, draft), written: draft.written) unless row

      event = found[row.google_event_id] || @client.event(@token, calendar_id, row.google_event_id)
      if event.nil? || event.status == "cancelled"
        row.update!(google_event_id: @client.insert_event(@token, calendar_id, draft), written: draft.written)
        tell(draft, deleted: true)
      elsif !event.same_as?(row.written)
        @client.update_event(@token, calendar_id, row.google_event_id, draft)
        row.update!(written: draft.written)
        tell(draft, deleted: false)
      elsif row.written != draft.written
        @client.update_event(@token, calendar_id, row.google_event_id, draft)
        row.update!(written: draft.written)
      end
    end

    # A lesson or class no longer in the calendar's weeks: one that is over keeps its event; one that
    # was cancelled (or moved beyond them) loses it.
    def take_away(calendar_id, row)
      record = row.record_type.constantize.find_by(id: row.record_id)
      over = record && record.ends_at <= @now && !%w[cancelled declined taken].include?(record.status)
      @client.delete_event(@token, calendar_id, row.google_event_id) unless over
      row.destroy!
    end

    def tell(draft, deleted:)
      what = draft.group_class? ? "Classes" : "Lessons"
      line = if deleted
        "#{what} can only be cancelled in HiCoach. We've put #{draft.title} back in your calendar."
      else
        "#{what} can only be moved in HiCoach. We've put #{draft.title} back as it was."
      end
      Notify.record(user: @connection.user, kind: "calendar_event_restored",
                    lesson: draft.group_class? ? nil : Lesson.find_by(id: draft.key.last),
                    data: { title: draft.title, deleted: deleted, line: line, record_type: draft.key.first, record_id: draft.key.last })
    end
  end
end
