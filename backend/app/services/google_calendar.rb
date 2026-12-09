# The coach's Google Calendar (spec, "Google Calendar sync", decisions of 9 Dec 2026). The coach
# connects their Google account; HiCoach reads which calendars they have and when they are busy in
# the ones they choose (never what an event is), and busy times block lesson times.
#
# The keys are GOOGLE_CALENDAR_CLIENT_ID and GOOGLE_CALENDAR_CLIENT_SECRET, a web OAuth client in
# HiCoach's Google Cloud project (docs/deploy/staging.md, "Google Calendar"); without them
# connecting is off. Tests put GoogleCalendar::Fake in place of the client.
#
# A client answers:
#   auth_url(state:, redirect_uri:)       -> Google's page where the coach says yes
#   exchange(code:, redirect_uri:)        -> Tokens, for the code Google sends back
#   refresh(refresh_token)                -> Tokens (refresh_token nil: keep the one held).
#                                            Raises AccessLost when Google no longer allows it.
#   revoke(token)                         -> gives up HiCoach's access
#   calendars(access_token)               -> [Calendar]: the calendars the coach can see busy times in
#   busy(access_token, ids:, from:, to:)  -> [Span]: when the coach is busy in those calendars
module GoogleCalendar
  # What HiCoach asks Google for: the list of calendars, busy times only, and calendars HiCoach
  # makes itself (for lessons, written in a later piece). Never what an event is called or says.
  SCOPES = %w[calendar.calendarlist.readonly calendar.freebusy calendar.app.created]
           .map { "https://www.googleapis.com/auth/#{_1}" }.freeze
  # How far ahead busy times are read, and how much of it one question to Google covers.
  WEEKS_AHEAD = 12
  SPAN_PER_QUESTION = 28.days
  # Google answers for at most this many calendars at once.
  MOST_CALENDARS = 50
  # Where Google sends the coach back to, on this backend.
  RETURN_PATH = "calendar/google/return".freeze
  # Where the coach is then sent: the coach app's calendar screen (the app's addresses follow a #).
  APP_PATH = "#/settings/calendar".freeze
  COACH_APP = "https://coach.hicoach.app".freeze

  # Google couldn't be reached, or refused the request.
  class Unavailable < StandardError; end
  # Google no longer lets HiCoach in: the coach removed its access, or it ran out.
  class AccessLost < StandardError; end

  # scopes: what the coach allowed (Google lets them untick some).
  Tokens = Data.define(:access_token, :refresh_token, :expires_at, :scopes)
  # main: the account's own calendar; its id is the account's email address.
  Calendar = Data.define(:id, :name, :main)
  Span = Data.define(:starts_at, :ends_at)

  class << self
    attr_writer :client
  end

  def self.client
    return @client if defined?(@client)

    @client = build
  end

  def self.on? = !client.nil?

  def self.build
    id = ENV["GOOGLE_CALENDAR_CLIENT_ID"].presence
    secret = ENV["GOOGLE_CALENDAR_CLIENT_SECRET"].presence
    return nil unless id && secret

    Google.new(client_id: id, client_secret: secret)
  end

  def self.return_url = WebAddress.url(RETURN_PATH)

  # COACH_APP_URL is the coach app's address; coach.hicoach.app without it.
  def self.app_url(result)
    base = ENV.fetch("COACH_APP_URL", "").strip.delete_suffix("/").presence || COACH_APP
    "#{base}/#{APP_PATH}?calendar=#{result}"
  end

  # The signed note that goes to Google and comes back: who is connecting. It lasts 15 minutes.
  def self.state_for(user) = verifier.generate(user.id, purpose: :connect, expires_in: 15.minutes)

  def self.user_for(state) = (id = verifier.verified(state.to_s, purpose: :connect)) && User.find_by(id: id)

  def self.verifier = Rails.application.message_verifier("google_calendar")
end
