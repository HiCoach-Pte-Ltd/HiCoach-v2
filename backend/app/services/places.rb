# Lesson places from Google Maps (spec, "Lesson places from Google Maps, 8 Dec 2026"). A place is
# picked from Google's suggestions so it has a map position. The key is GOOGLE_MAPS_API_KEY; without
# it place search is off. The app never holds the key: it asks this backend, which asks Google.
# Tests put Places::Fake in place of the finder.
#
# A finder answers:
#   suggest(text, session:)              -> [Suggestion]: Google's suggestions for what was typed
#   details(google_place_id, session:)   -> Details: the place's address and position
#
# What may be kept (Google's Places policies, read 8 Dec 2026): the place's id for as long as needed,
# and its position for up to 30 days, after which it is asked for again or cleared.
module Places
  # Typing fewer letters than this asks Google nothing.
  MIN_LETTERS = 3
  # The longest text sent to Google (a lesson's place is up to 120 characters).
  MAX_LETTERS = 120
  # Shown under the suggestions: Google asks for it when its results aren't on a Google map.
  CREDIT = "Google Maps".freeze
  # What one search may be grouped under for Google's billing: a UUID the app makes up.
  SESSION = /\A[A-Za-z0-9_-]{1,36}\z/
  GOOGLE_PLACE_ID = /\A[A-Za-z0-9_-]{1,300}\z/
  # Where "Google answers" is remembered, for how long, and what Google is asked to find out.
  WORKING_KEY = "places/working".freeze
  DOWN_FOR = 1.minute
  PROBE = "Singapore".freeze

  # Google couldn't be reached, or refused the request.
  class Unavailable < StandardError; end
  # Google knows no place with that id.
  class NotFound < StandardError; end

  Suggestion = Data.define(:google_place_id, :name, :address)
  Details = Data.define(:google_place_id, :address, :latitude, :longitude)

  def self.finder
    return @finder if defined?(@finder)

    @finder = build
  end

  class << self
    attr_writer :finder
  end

  def self.on? = !finder.nil?

  # Whether a place can be picked right now: there is a key, and Google answers. For a minute after
  # Google couldn't be reached it counts as not working without asking again; after that, Google is
  # asked once to see. While it isn't working a place may be typed as before (spec, "While place
  # search isn't working").
  def self.working?
    return false unless on?

    Rails.cache.fetch(WORKING_KEY, expires_in: DOWN_FOR) { answers? }
  end

  def self.answers?
    PlaceRequestCount.add("suggestions")
    finder.suggest(PROBE, session: nil)
    true
  rescue Unavailable
    false
  end

  def self.down! = Rails.cache.write(WORKING_KEY, false, expires_in: DOWN_FOR)

  def self.build
    key = ENV["GOOGLE_MAPS_API_KEY"].presence
    key && Google.new(api_key: key)
  end

  # Google's suggestions for what a person typed. Nothing is asked for under MIN_LETTERS letters.
  def self.suggest(text, session: nil)
    typed = text.to_s.squish.first(MAX_LETTERS)
    return [] if typed.length < MIN_LETTERS

    PlaceRequestCount.add("suggestions")
    finder.suggest(typed, session: clean_session(session))
  rescue Unavailable
    down!
    raise
  end

  # Saves the place a person picked, with its address and position from Google, and returns it.
  # A place already saved with a position that is still fresh asks Google nothing.
  def self.pick(google_place_id, session: nil, now: Time.current)
    raise NotFound, "not a Google place id" unless google_place_id.to_s.match?(GOOGLE_PLACE_ID)

    place = Place.find_by(google_place_id: google_place_id)
    return place if place&.position?(now)

    fetch!(place, google_place_id, session: clean_session(session), now: now)
  end

  # The place with a position no older than Google allows: asks Google again when it has run out.
  def self.refresh(place, now: Time.current)
    return place if place.position?(now)

    fetch!(place, place.google_place_id, session: nil, now: now)
  end

  # What a lesson's or class's screen shows about its place beyond the words: the saved place's id
  # (nil for a place that was only typed), the "Court or meeting point" line, and the address that
  # opens Google Maps at the place for directions.
  def self.shown(record)
    { id: record.place_id, detail: record.location_detail, maps_url: maps_url(record) }
  end

  # The place as a student, a parent and HiCoach's staff read it, with its "Court or meeting point" line as the
  # coach's app shows it: "Kallang Tennis Centre · Court 3". nil for a record with no place yet.
  def self.line(record) = words(record.location_name, record.location_detail)
  def self.words(name, detail) = [ name.presence, detail.presence ].compact.join(" · ").presence

  # Said of a lesson with no place, to the coach and the student.
  NONE_YET = "No place agreed yet".freeze

  # Google's own link format (developers.google.com/maps/documentation/urls): the words to search
  # for and, so the right place opens, Google's id for it. It needs no key and costs nothing.
  def self.maps_url(record)
    return nil unless record.place && record.location_name.present?

    "https://www.google.com/maps/search/?#{{ api: 1, query: record.location_name, query_place_id: record.place.google_place_id }.to_query}"
  end

  def self.clean_session(session) = session.to_s.match?(SESSION) ? session.to_s : nil

  # Google sometimes answers with a newer id for the same place; the row keeps the id it was found by.
  def self.fetch!(place, google_place_id, session:, now:)
    PlaceRequestCount.add("look_ups")
    details = finder.details(google_place_id, session: session)
    place ||= Place.find_or_initialize_by(google_place_id: google_place_id)
    place.update!(address: details.address, latitude: details.latitude, longitude: details.longitude,
                  position_fetched_at: now)
    place
  rescue Unavailable
    down!
    raise
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
    # Two people picked the same new place at the same moment: the other one saved it.
    Place.find_by!(google_place_id: google_place_id)
  end
  private_class_method :clean_session, :fetch!, :answers?, :down!
end
