module GoogleCalendar
  # Reads when the coach is busy, over the next WEEKS_AHEAD weeks, in the calendars they chose, and
  # keeps it as CalendarBusyBlock rows of the connection (which block lesson times). Only the times
  # are kept. Times already past are left as they were, and so are any other connection's. Raises
  # Unavailable or AccessLost (Access) when Google can't be read; the rows kept stay as they were,
  # except that losing access clears them. The person can disconnect, lose access or tick other calendars
  # while Google answers: what it says then is not kept.
  class BusyTimes
    def initialize(connection, now:)
      @connection = connection
      @now = now
    end

    def call
      from = @now.beginning_of_hour
      to = from + WEEKS_AHEAD.weeks
      asked = @connection.blocking_calendar_ids
      spans = read(from, to)
      CalendarBusyBlock.transaction do
        @connection.lock!
        next if @connection.access_lost? || @connection.blocking_calendar_ids != asked

        @connection.calendar_busy_blocks.where("ends_at > ?", from).delete_all
        rows = spans.map do
          { calendar_connection_id: @connection.id, user_id: @connection.user_id, starts_at: _1.starts_at, ends_at: _1.ends_at,
            created_at: @now, updated_at: @now }
        end
        CalendarBusyBlock.insert_all!(rows) if rows.any?
        @connection.update!(busy_read_at: @now)
      end
      spans
    rescue ActiveRecord::RecordNotFound
      raise AccessLost, "disconnected while Google was asked"
    end

    private

    def read(from, to)
      ids = @connection.blocking_calendar_ids.first(MOST_CALENDARS)
      return [] if ids.empty?

      starts = []
      start = from
      while start < to
        starts << start
        start += SPAN_PER_QUESTION
      end
      spans = Access.new(@connection, now: @now).use do |token|
        starts.flat_map { GoogleCalendar.client.busy(token, ids: ids, from: _1, to: [ _1 + SPAN_PER_QUESTION, to ].min) }
      end
      merge(spans.select { _1.ends_at > _1.starts_at })
    end

    # Overlapping or touching times become one (two calendars busy at once, or one time read twice).
    def merge(spans)
      spans.sort_by(&:starts_at).each_with_object([]) do |span, merged|
        last = merged.last
        if last && span.starts_at <= last.ends_at
          merged[-1] = Span.new(starts_at: last.starts_at, ends_at: [ last.ends_at, span.ends_at ].max)
        else
          merged << span
        end
      end
    end
  end
end
