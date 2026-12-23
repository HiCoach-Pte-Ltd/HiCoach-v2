# Apple Calendar on the iPhone (slice 9; spec, "Google Calendar sync", "Slice 9's choices").
# Apple has no web API for iCloud Calendar, so the iPhone app reads the phone's calendars and sends
# HiCoach the times its person is busy. They are kept as the connection's CalendarBusyBlock rows, which
# block lesson times for a coach and show as "Busy for you" to a student, exactly as Google's do. Only
# times: no title, place or note of a person's events is taken, kept or logged (the logs filter
# `spans`). Nothing here asks for Google's keys, so it works where Google Calendar is switched off.
#
# A person has one calendar connection: Google's, or Apple Calendar on one iPhone. The iPhone's belongs
# to the sign-in it was turned on in, and the database removes it with that allowlisted_jwts row, and
# its busy times with it: signing out, switching the account off, a password change and the 30 days
# running out all end it. Only that sign-in sends its busy times. The busy times are kept as last sent;
# nothing reads them again before a booking, since only the phone can.
#
# The phone's HiCoach calendar holds the person's lessons and group classes (sync): the rules are
# GoogleCalendar::WriteLessons's, run against PhoneCalendars::Phone in place of Google's client. The
# phone sends only the events HiCoach wrote there, and their words are compared, never kept or logged
# (the logs filter `events`).
#
# Refused (Requests::Refused): invalid_phone_calendar (422) for input the app should never send, and
# calendar_other_on (409) while Google Calendar or another iPhone has it and `replace` wasn't sent.
module PhoneCalendars
  # The app makes the id (it is never the push token).
  PHONE_ID = /\A[A-Za-z0-9_-]{8,100}\z/
  MOST_SPANS = 2_000
  # The HiCoach calendar from yesterday to 13 weeks ahead: a coach with 20 lessons a day has under 2,000.
  MOST_EVENTS = 2_000
  # What an event of the HiCoach calendar may carry, and how long each text may be (far more than
  # HiCoach writes: a class's notes name up to 30 students). A longer text is cut, so it can't be as
  # HiCoach wrote it and counts as changed.
  EVENT_TEXTS = { "key" => 100, "title" => 1_000, "location" => 1_000, "notes" => 10_000 }.freeze
  EVENT_FIELDS = (EVENT_TEXTS.keys + %w[starts_at ends_at]).freeze
  # A busy event longer than this (a camp of several days is fine) is taken as garbage.
  LONGEST = 14.days
  # Busy times are kept from a day ago (an event going on now) to a day past the 12 weeks (a phone whose
  # clock is ahead). A span is cut to that window, and one wholly outside it is left out, so one odd
  # event never stops the phone's other times from being taken.
  SLACK = 1.day
  # The words of the spec's choice 3, "One calendar at a time".
  GOOGLE_ON = "Google Calendar is connected. Using Apple Calendar disconnects it, and your coming lessons leave Google Calendar.".freeze
  OTHER_IPHONE = "Apple Calendar is on, on another iPhone.".freeze
  # After it replaced Google Calendar, when Google didn't let the coming lessons go (GoogleCalendar::Disconnect#call).
  GOOGLE_LEFT = {
    "soon" => "Apple Calendar is on. Your coming lessons are still in Google Calendar for now. HiCoach takes them out once Google answers.",
    "left" => "Apple Calendar is on, but your coming lessons may still be in Google Calendar too. To remove them, delete the calendar " \
              "called HiCoach in Google Calendar."
  }.freeze

  # A coach's iPhone that has sent nothing for this long is told of (tell_quiet).
  QUIET_AFTER = 3.days

  # Turns Apple Calendar on for this sign-in's iPhone (an AllowlistedJwt) and returns the connection.
  # With Google Calendar or another iPhone on, it refuses unless replace is true, and then turns that
  # one off first (Google's through GoogleCalendar::Disconnect). The same phone again keeps its row
  # and its busy times. The block is given where Google Calendar's coming lessons are, when it was replaced.
  def self.turn_on(sign_in, phone_id:, replace:, &google_left)
    Import::V1::Quiet.refuse!("turn on Apple Calendar")
    check_phone_id!(phone_id)
    refuse "replace is true or false." unless [ true, false, nil ].include?(replace)

    attempts = 0
    begin
      decide_and_save(sign_in, phone_id, replace == true, &google_left)
    rescue ActiveRecord::RecordNotUnique
      # Another request saved first: this phone sent twice at once, or two iPhones of the person turned
      # it on at once. The decision is made again, so the second iPhone is refused or replaces the first.
      attempts += 1
      retry if attempts < 2
      raise
    end
  end

  # Replaces the busy times of this sign-in's iPhone with this phone_id, from now to WEEKS_AHEAD weeks
  # ahead: spans is [{starts_at, ends_at}] as ISO 8601 text. nil when the sign-in has no such iPhone
  # (another login's, another sign-in's, or turned off): another sign-in of the same login on that
  # phone turns it on again first, which moves it to that sign-in.
  def self.busy(sign_in, phone_id:, spans:, now: Time.current)
    Import::V1::Quiet.refuse!("record an iPhone's busy times")
    check_phone_id!(phone_id)
    connection = CalendarConnection.iphone.find_by(allowlisted_jwt_id: sign_in.id, phone_id: phone_id)
    return unless connection

    times = read_spans(spans, now)
    CalendarBusyBlock.transaction do
      # One phone sending twice at once: the second waits, then replaces what the first wrote.
      connection.lock!
      connection.calendar_busy_blocks.where("ends_at > ?", now).delete_all
      rows = times.select { |_, ends_at| ends_at > now }.map do |starts_at, ends_at|
        { calendar_connection_id: connection.id, user_id: connection.user_id, starts_at:, ends_at:, created_at: now, updated_at: now }
      end
      CalendarBusyBlock.insert_all!(rows) if rows.any?
      connection.update!(busy_read_at: now)
    end
    connection
  rescue ActiveRecord::RecordNotFound
    nil # turned off, or signed out, while this was on its way
  end

  # Brings this sign-in's iPhone's HiCoach calendar up to date. calendar_found: whether the phone has
  # its HiCoach calendar; events: what that calendar holds now, [{key, title, location, notes,
  # starts_at, ends_at}], only the events with a key HiCoach gave them. Answers {make_calendar, put,
  # remove}: make a new, empty HiCoach calendar first; write these events (by key, a new one or in
  # place of the one there); take these keys away. A key HiCoach never gave is left alone. nil when
  # the sign-in has no such iPhone, as for busy.
  def self.sync(sign_in, phone_id:, calendar_found:, events:, now: Time.current)
    Import::V1::Quiet.refuse!("bring an iPhone's HiCoach calendar up to date")
    check_phone_id!(phone_id)
    refuse "calendar_found is true or false." unless [ true, false ].include?(calendar_found)
    found = read_events(events)
    connection = CalendarConnection.iphone.find_by(allowlisted_jwt_id: sign_in.id, phone_id: phone_id)
    return unless connection

    CalendarConnection.transaction do
      # The same sync sent twice at once: the second waits, then answers from what the first left.
      connection.lock!
      phone = Phone.new(connection, calendar_found: calendar_found, events: found)
      GoogleCalendar::WriteLessons.new(connection, now: now, client: phone).call
      phone.answer
    end
  rescue ActiveRecord::RecordNotFound
    nil # turned off, or signed out, while this was on its way
  end

  # Turns Apple Calendar off for the login, whichever iPhone has it: its busy times go at once. False
  # when it isn't on.
  def self.turn_off(user)
    Import::V1::Quiet.refuse!("turn off Apple Calendar")
    user.calendar_connections.iphone.destroy_all.any?
  end

  # Tells each person whose iPhone's connection goes with these sign-ins, once (calendar_access_lost, as when Google stops
  # HiCoach's access): the times they're busy no longer count, and nothing else would say so.
  def self.tell_ended(sign_ins)
    CalendarConnection.iphone.where(allowlisted_jwt_id: sign_ins.select(:id)).includes(user: :coach_profile).find_each do |connection|
      Notify.record(user: connection.user, kind: "calendar_access_lost", data: { to_coach: connection.user.coach_profile.present?, iphone: true })
    end
  end

<<<<<<< HEAD
  # Every morning (config/recurring.yml): tells a coach once when their iPhone last sent its busy times 3 days ago or more,
  # because HiCoach wasn't opened, its calendar access was taken away, or it is a new iPhone. Told again only after it has sent
  # and gone quiet again. A week back is far enough to catch up on mornings the jobs were down.
  def self.tell_quiet(now: Time.current)
    CalendarConnection.iphone.where(busy_read_at: now - 1.week..now - QUIET_AFTER).joins(user: :coach_profile).includes(:user).find_each do |connection|
      sent_at = connection.busy_read_at
      next if Notification.where(user: connection.user, kind: "calendar_quiet").exists?([ "created_at > ?", sent_at ])

      Notify.record(user: connection.user, kind: "calendar_quiet", data: { sent_on: sent_at.to_date.iso8601 })
    end
  end

=======
>>>>>>> origin/main
  def self.decide_and_save(sign_in, phone_id, replace)
    user = sign_in.user
    mine = user.calendar_connections
    other_phones = mine.iphone.where.not(phone_id: phone_id)
    if mine.google.or(other_phones).exists?
      raise Requests::Refused.new("calendar_other_on", mine.google.exists? ? GOOGLE_ON : OTHER_IPHONE) unless replace

      lessons = GoogleCalendar::Disconnect.new(user).call
      yield lessons if block_given?
      other_phones.destroy_all
    end
    save(user, sign_in, phone_id)
  end

  def self.save(user, sign_in, phone_id)
    CalendarConnection.transaction do
      connection = user.calendar_connections.iphone.find_or_initialize_by(phone_id: phone_id)
      connection.update!(allowlisted_jwt: sign_in)
      connection
    end
  end

  # [[starts_at, ends_at]] from what the phone sent, cut to the window, or refused as a whole when its
  # shape is wrong.
  def self.read_spans(spans, now)
    refuse "spans is a list of up to #{MOST_SPANS.to_fs(:delimited)} times." unless spans.is_a?(Array) && spans.size <= MOST_SPANS

    from = now - SLACK
    to = now + GoogleCalendar::WEEKS_AHEAD.weeks + SLACK
    spans.filter_map do |span|
      span = span.transform_keys(&:to_s) if span.is_a?(Hash)
      refuse "Each span has starts_at and ends_at, and nothing else." unless span.is_a?(Hash) && span.keys.sort == %w[ends_at starts_at]

      starts_at, ends_at = span.values_at("starts_at", "ends_at").map { time(_1) }
      refuse "starts_at and ends_at are ISO 8601 times." unless starts_at && ends_at
      refuse "Each span ends after it starts, and lasts up to 14 days." unless ends_at > starts_at && ends_at - starts_at <= LONGEST

      [ [ starts_at, from ].max, [ ends_at, to ].min ] if ends_at > from && starts_at < to
    end
  end

  # { key => Phone::Event } from what the phone sent, or refused as a whole when its shape is
  # wrong.
  # shortcut: two events with one key (copied on the phone): the last is compared and the other left
  # alone; have the answer remove copies if iPhones turn out to copy HiCoach's events.
  def self.read_events(events)
    refuse "events is a list of up to #{MOST_EVENTS.to_fs(:delimited)} events." unless events.is_a?(Array) && events.size <= MOST_EVENTS

    events.to_h do |event|
      event = event.transform_keys(&:to_s) if event.is_a?(Hash)
      unless event.is_a?(Hash) && %w[key starts_at ends_at].all? { event.key?(_1) } && (event.keys - EVENT_FIELDS).empty?
        refuse "Each event has key, starts_at and ends_at, may have title, location and notes, and nothing else."
      end
      texts = EVENT_TEXTS.to_h do |field, longest|
        value = event[field]
        refuse "key is text, and title, location and notes are text or null." unless value.is_a?(String) || (value.nil? && field != "key")
        [ field, value&.first(longest) ]
      end
      starts_at, ends_at = event.values_at("starts_at", "ends_at").map { time(_1) }
      refuse "starts_at and ends_at are ISO 8601 times." unless starts_at && ends_at

      [ texts["key"], Phone::Event.from_phone(id: texts["key"], status: "confirmed", summary: texts["title"], location: texts["location"],
                                              description: texts["notes"], starts_at: starts_at, ends_at: ends_at) ]
    end
  end

  def self.time(value)
    Time.zone.iso8601(value) if value.is_a?(String)
  rescue ArgumentError
    nil
  end

  def self.check_phone_id!(phone_id)
    refuse "phone_id is 8 to 100 letters, digits, - or _." unless phone_id.is_a?(String) && phone_id.match?(PHONE_ID)
  end

  def self.refuse(message) = raise(Requests::Refused.new("invalid_phone_calendar", message))
  private_class_method :decide_and_save, :save, :read_spans, :read_events, :time, :check_phone_id!, :refuse
end
