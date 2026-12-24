# "Add to calendar" on a lesson or a group class, for a coach whose lessons don't go into Google
# Calendar or Apple Calendar by themselves (spec, "Google Calendar sync", Joshua, 9 Dec 2026; Apple
# Calendar, slice 9's choice 14): a calendar file
# (iCalendar, .ics) with it as the HiCoach calendar would show it (GoogleCalendar::Events). Apple's
# Calendar, Outlook and Google Calendar all open it; on an iPhone, Safari offers to add it straight away.
#
# The file is served at a link that names nothing (calendar/lesson?t=..., calendar/class?t=...),
# signed so that only the coach's app can make one, and good for an hour.
module LessonCalendarFile
  LIFE = 1.hour

  # Each kind of link, and the status its record must have.
  KINDS = { "lesson" => [ "Lesson", "confirmed" ], "class" => [ "GroupClass", "open" ] }.freeze

  # Shown for a confirmed lesson or an open class that hasn't ended, when the coach has no calendar
  # that HiCoach keeps up to date: no Google Calendar it can write (none connected, access lost, or
  # Google Calendar off on this server) and no Apple Calendar on an iPhone (spec, slice 9's choice 14).
  def self.offered?(record, now:) = to_come?(record, now: now) && !in_a_calendar?(record.coach_profile.user_id)

  # Confirmed or open, and not over.
  def self.to_come?(record, now:) = on?(record) && record.ends_at > now

  # Whether the coach has a calendar that HiCoach keeps up to date.
  def self.in_a_calendar?(user_id)
    CalendarConnection.iphone.exists?(user_id: user_id) || (GoogleCalendar.on? && CalendarConnection.readable.exists?(user_id: user_id))
  end

  def self.url(record)
    kind = kind_of(record)
    token = verifier.generate(record.id, purpose: "#{kind}_file", expires_in: LIFE)
    "#{WebAddress.url("calendar/#{kind}")}?#{{ t: token }.to_query}"
  end

  # The lesson or class a link names; nil for a link that is wrong or too old, or when it is no longer on.
  def self.find(kind, token)
    id = verifier.verified(token.to_s, purpose: "#{kind}_file")
    record = id && KINDS.fetch(kind).first.constantize.find_by(id: id)
    record if record && on?(record)
  end

  def self.kind_of(record) = KINDS.find { |_, (model, _)| model == record.class.name }.first

  def self.on?(record) = record.status == KINDS.fetch(kind_of(record)).last

  def self.verifier = Rails.application.message_verifier("lesson_calendar_file")

  # The file's text: one event, times in UTC, lines folded at 75 octets and ended with CRLF.
  def self.text(record, now:)
    draft = GoogleCalendar::Events.draft(record)
    lines = [ "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//HiCoach//Lessons//EN", "CALSCALE:GREGORIAN", "METHOD:PUBLISH",
              "BEGIN:VEVENT", "UID:#{kind_of(record)}-#{record.id}@hicoach.app", "DTSTAMP:#{stamp(now)}",
              "DTSTART:#{stamp(draft.starts_at)}", "DTEND:#{stamp(draft.ends_at)}",
              "SUMMARY:#{escape(draft.summary)}", ("LOCATION:#{escape(draft.location)}" if draft.location.present?),
              "DESCRIPTION:#{escape(draft.description)}", "END:VEVENT", "END:VCALENDAR" ].compact
    lines.map { fold(_1) }.join("\r\n") + "\r\n"
  end

  def self.stamp(time) = time.utc.strftime("%Y%m%dT%H%M%SZ")

  # Backslashes, semicolons and commas are escaped; a new line, of any kind, is written as \n,
  # so nothing typed can end the line it is on.
  def self.escape(text) = text.to_s.gsub(/[\\;,]/) { "\\#{_1}" }.gsub(/\r\n?|\n/) { "\\n" }

  # A line longer than 75 octets goes on in lines that start with a space, never splitting a character.
  def self.fold(line)
    parts = [ +"" ]
    line.each_char do |char|
      limit = parts.size == 1 ? 75 : 74
      parts << +"" if parts.last.bytesize + char.bytesize > limit
      parts.last << char
    end
    parts.join("\r\n ")
  end
end
