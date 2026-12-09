# "Add to calendar" on a lesson, for a coach whose lessons don't go into Google Calendar by
# themselves (spec, "Google Calendar sync", Joshua, 9 Dec 2026): a calendar file (iCalendar, .ics)
# with the lesson as the HiCoach calendar would show it (GoogleCalendar::Events). Apple's Calendar,
# Outlook and Google Calendar all open it; on an iPhone, Safari offers to add it straight away.
#
# The file is served at a link that names nothing (calendar/lesson?t=...), signed so that only the
# coach's app can make one, and good for a day.
module LessonCalendarFile
  PATH = "calendar/lesson".freeze
  LIFE = 1.day

  # Shown for a confirmed lesson that hasn't ended, when the coach has no Google Calendar that
  # HiCoach keeps up to date (none connected, access lost, or Google Calendar off on this server).
  def self.offered?(lesson, now:)
    return false unless lesson.status == "confirmed" && lesson.ends_at > now

    !(GoogleCalendar.on? && CalendarConnection.readable.exists?(user_id: lesson.coach_profile.user_id))
  end

  def self.url(lesson)
    token = verifier.generate(lesson.id, purpose: :lesson_file, expires_in: LIFE)
    "#{WebAddress.url(PATH)}?#{{ t: token }.to_query}"
  end

  # The lesson a link names, or nil for a link that is wrong or too old.
  def self.lesson_for(token)
    id = verifier.verified(token.to_s, purpose: :lesson_file)
    id && Lesson.find_by(id: id)
  end

  def self.verifier = Rails.application.message_verifier("lesson_calendar_file")

  # The file's text: one event, times in UTC, lines folded at 75 octets and ended with CRLF.
  def self.text(lesson, now:)
    draft = GoogleCalendar::Events.lesson(lesson)
    lines = [ "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//HiCoach//Lessons//EN", "CALSCALE:GREGORIAN", "METHOD:PUBLISH",
              "BEGIN:VEVENT", "UID:lesson-#{lesson.id}@hicoach.app", "DTSTAMP:#{stamp(now)}",
              "DTSTART:#{stamp(draft.starts_at)}", "DTEND:#{stamp(draft.ends_at)}",
              "SUMMARY:#{escape(draft.summary)}", ("LOCATION:#{escape(draft.location)}" if draft.location.present?),
              "DESCRIPTION:#{escape(draft.description)}", "END:VEVENT", "END:VCALENDAR" ].compact
    lines.map { fold(_1) }.join("\r\n") + "\r\n"
  end

  def self.stamp(time) = time.utc.strftime("%Y%m%dT%H%M%SZ")

  # Backslashes, semicolons and commas are escaped; a new line is written as \n.
  def self.escape(text) = text.to_s.gsub(/[\\;,]/) { "\\#{_1}" }.gsub(/\r?\n/) { "\\n" }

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
