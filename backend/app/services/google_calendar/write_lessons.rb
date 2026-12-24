module GoogleCalendar
  # Brings the coach's "HiCoach" calendar at Google in line with their lessons and classes (Events),
  # making the calendar first when there is none (shown in Google Calendar straight away). A
  # student's (or parent's) holds the lessons and classes they pay for (StudentEvents); one person who
  # both coaches and pays for lessons has both in the one calendar.
  #
  # The lesson is what counts, never the event (decided 9 Dec 2026): an event the coach deleted or
  # changed in Google Calendar is put back as the lesson says, and the coach is told in the app
  # (calendar_event_restored). An event HiCoach wrote is told from one the coach changed by
  # CalendarEvent#written. Cancelled lessons and classes lose their event; past ones keep theirs.
  #
  # A student's own calendar is theirs (Joshua, 10 Dec 2026): an event they deleted stays deleted
  # (its row is kept, marked DELETED, so it isn't written again), and one they changed is left as
  # they made it until the lesson itself changes.
  #
  # An event the person made repeat counts as changed: a coach's is put back as one event, a student's is left.
  #
  # An event of HiCoach's with no CalendarEvent is taken away, so no lesson is there twice: one left by an
  # earlier connection HiCoach couldn't clear (Google was down, or its access already gone), or one Google
  # made although its answer never came. Events the person added themself carry no key, and stay. Two logins
  # can share one Google account, and so one HiCoach calendar (two parents, say): nothing is taken away then,
  # as it may be the other's.
  #
  # An iPhone's HiCoach calendar runs the same rules (PhoneCalendars.sync): its client is
  # PhoneCalendars::Phone, which answers with the events the phone sent and turns what would be
  # written at Google into the answer to the phone. Its connection has no token.
  class WriteLessons
    NAME = "HiCoach".freeze
    # How HiCoach knows its own calendar again when a coach connects the same account again.
    ABOUT = "Lessons booked with HiCoach. HiCoach keeps this calendar up to date.".freeze

    def initialize(connection, now:, client: GoogleCalendar.client)
      @connection = connection
      @now = now
      @client = client
    end

    DELETED = { "deleted" => true }.freeze

    def call
      return write_or_make_again unless @connection.google?

      Access.new(@connection, now: @now).use do |token|
        @token = token
        write_or_make_again
      end
    end

    private

    def write_or_make_again
      write
    rescue CalendarGone
      # The coach deleted the whole calendar: it is made again, with every event, and nobody is told.
      CalendarEvent.where(calendar_connection: @connection).delete_all
      @connection.calendar_events.reset
      @connection.update!(hicoach_calendar_id: nil)
      write
    end

    def write
      had_calendar = @connection.hicoach_calendar_id.present?
      calendar_id = hicoach_calendar
      user = @connection.user
      to = @now + WEEKS_AHEAD.weeks
      coaching = user.coach_profile ? Events.new(user.coach_profile, from: @now, to: to).call : {}
      drafts = StudentEvents.new(user, from: @now, to: to).call.merge(coaching)
      rows = @connection.calendar_events.to_a.index_by(&:key)
      found = had_calendar ? events_in(calendar_id, unless_gone: rows.empty? && drafts.empty?) : {}
      strays(found, rows).each { @client.delete_event(@token, calendar_id, _1.id) }
      drafts.each_value do |draft|
        coaching.key?(draft.key) ? put(calendar_id, draft, rows[draft.key], found) : put_student(calendar_id, draft, rows[draft.key], found)
      end
      (rows.keys - drafts.keys).each { take_away(calendar_id, rows[_1]) }
    end

    # { Google's id => Event } from yesterday on. unless_gone: with nothing to write or take away, a calendar
    # the person deleted isn't made again.
    def events_in(calendar_id, unless_gone:)
      @client.events(@token, calendar_id, from: @now - 1.day, to: @now + (WEEKS_AHEAD + 1).weeks).index_by(&:id)
    rescue CalendarGone
      raise unless unless_gone

      {}
    end

    def strays(found, rows)
      return [] if CalendarConnection.where(hicoach_calendar_id: @connection.hicoach_calendar_id).where.not(id: @connection.id).exists?

      known = rows.values.map(&:google_event_id)
      found.values.select do |event|
        event.key && event.status != "cancelled" && event.ends_at > @now && known.exclude?(event.id) && known.exclude?(event.repeat_of)
      end
    end

    def hicoach_calendar
      return @connection.hicoach_calendar_id if @connection.hicoach_calendar_id.present?

      # One an earlier run made is used: Google can make it and then fail to answer, or to show it.
      id = @client.calendars(@token).find(&:hicoach)&.id || @client.create_calendar(@token, name: NAME, description: ABOUT)
      @client.show_calendar(@token, id)
      @connection.update!(hicoach_calendar_id: id)
      id
    end

    def put(calendar_id, draft, row, found)
      return write_first(calendar_id, draft) unless row

      event = found[row.google_event_id] || @client.event(@token, calendar_id, row.google_event_id)
      if event.nil? || event.status == "cancelled"
        row.update!(google_event_id: @client.insert_event(@token, calendar_id, draft), written: draft.written)
        tell(draft, deleted: true)
      elsif !event.same_as?(row.written)
        rewrite(calendar_id, draft, row, event)
        tell(draft, deleted: false)
      elsif row.written != draft.written
        rewrite(calendar_id, draft, row, event)
      end
    end

    def write_first(calendar_id, draft)
      id = @client.insert_event(@token, calendar_id, draft)
      CalendarEvent.create!(calendar_connection: @connection, record_type: draft.key.first, record_id: draft.key.last,
                            google_event_id: id, written: draft.written)
    rescue ActiveRecord::InvalidForeignKey
      # They disconnected meanwhile: this one, which Disconnect doesn't know of, goes too.
      @client.delete_event(@token, calendar_id, id)
      raise Unavailable, "disconnected while lessons were being written"
    end

    # A lesson in a student's calendar: written, and rewritten when the lesson changes, but never put
    # back once they deleted it.
    def put_student(calendar_id, draft, row, found)
      return put(calendar_id, draft, row, found) unless row
      return if row.written == DELETED

      event = found[row.google_event_id] || @client.event(@token, calendar_id, row.google_event_id)
      if event.nil? || event.status == "cancelled"
        row.update!(written: DELETED)
      elsif row.written != draft.written
        rewrite(calendar_id, draft, row, event)
      end
    end

    # One the person made repeat is written anew, once, and theirs taken away with every day of it.
    def rewrite(calendar_id, draft, row, event)
      if event.repeats
        row.update!(google_event_id: @client.insert_event(@token, calendar_id, draft), written: draft.written)
        @client.delete_event(@token, calendar_id, event.id)
      else
        @client.update_event(@token, calendar_id, event.id, draft)
        row.update!(written: draft.written)
      end
    end

    # A lesson or class no longer in the calendar's weeks: one that is over keeps its event; one that
    # was cancelled (or moved beyond them) loses it.
    def take_away(calendar_id, row)
      record = row.record_type.constantize.find_by(id: row.record_id)
      over = record && record.ends_at <= @now && !%w[cancelled declined taken].include?(record.status)
      @client.delete_event(@token, calendar_id, row.google_event_id) unless over || row.written == DELETED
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
                    data: { title: draft.title, deleted: deleted, line: line, record_type: draft.key.first, record_id: draft.key.last,
                            calendar: @connection.provider })
    end
  end
end
