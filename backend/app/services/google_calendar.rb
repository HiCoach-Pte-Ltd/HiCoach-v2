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
#   create_calendar(access_token, name:, description:) -> the id of a new calendar HiCoach makes
#   show_calendar(access_token, id)       -> switches that calendar to shown in Google Calendar
#   events(access_token, calendar_id, from:, to:) -> [Event] in it, deleted ones too
#   event(access_token, calendar_id, id)  -> Event, or nil when Google no longer has it
#   insert_event(access_token, calendar_id, draft) -> the new event's id
#   update_event(access_token, calendar_id, id, draft)
#   delete_event(access_token, calendar_id, id) (one already gone is no fault)
# The event calls raise CalendarGone when the coach deleted HiCoach's calendar itself.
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
  # A coach who started in the phone app goes to this page, which opens the app again at the coach's
  # calendar screen (PHONE_APP); a student goes to it with ?for=student, which opens the student's
  # (STUDENT_PHONE_APP). The app answers addresses starting com.app.hicoach://app (AndroidManifest.xml
  # and Info.plist) and opens only a calendar screen from them; they carry the result and nothing else.
  PHONE_PATH = "calendar/google/phone".freeze
  PHONE_APP = "com.app.hicoach://app/settings/calendar".freeze
  STUDENT_PHONE_APP = "com.app.hicoach://app/my/account/calendar".freeze
  PHONE_STATE = "phone.".freeze
  STUDENT_PHONE_STATE = "phone.student.".freeze
  # A student who started in a browser: a note that has run out names nobody, so this says where they
  # go back to when the browser isn't signed in either.
  STUDENT_STATE = "student.".freeze
  RESULTS = %w[connected cancelled not_allowed expired unavailable].freeze

  # Google couldn't be reached, or refused the request.
  class Unavailable < StandardError; end
  # Google no longer lets HiCoach in: the coach removed its access, or it ran out.
  class AccessLost < StandardError; end
  # The "HiCoach" calendar is no longer there: the coach deleted it.
  class CalendarGone < StandardError; end

  # scopes: what the coach allowed (Google lets them untick some).
  Tokens = Data.define(:access_token, :refresh_token, :expires_at, :scopes)
  # main: the account's own calendar; its id is the account's email address.
  # hicoach: a calendar HiCoach made (its lessons), never one whose busy times count.
  Calendar = Data.define(:id, :name, :main, :hicoach) do
    def initialize(id:, name:, main:, hicoach: false) = super
  end
  # An event in the "HiCoach" calendar as Google has it now. status "cancelled": deleted.
  Event = Data.define(:id, :status, :summary, :location, :description, :starts_at, :ends_at) do
    # Whether it is still as HiCoach wrote it (CalendarEvent#written).
    def same_as?(written)
      summary.to_s == written["summary"].to_s && location.to_s == written["location"].to_s &&
        description.to_s == written["description"].to_s && starts_at.to_i == Time.iso8601(written["starts_at"]).to_i &&
        ends_at.to_i == Time.iso8601(written["ends_at"]).to_i
    end
  end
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
  def self.app_url(result) = "#{app_link(APP_PATH.delete_prefix('#/'))}?calendar=#{result}"

  # The same screen in the phone app, or the student's.
  def self.phone_url(result, student: false) = "#{student ? STUDENT_PHONE_APP : PHONE_APP}?calendar=#{result}"

  # The page that opens the phone app again, for a note made there (from_phone?).
  def self.phone_page(result, state) = "/#{PHONE_PATH}?calendar=#{result}#{'&for=student' if state.to_s.start_with?(STUDENT_PHONE_STATE)}"

  # Who goes back to a student's screen: anyone without a coach profile. A coach goes to the coach's,
  # wherever they started.
  def self.student?(user) = user.coach_profile.nil?

  # Google's page where the person says yes; Google then sends them to return_url with the note.
  def self.connect_url(user, phone: false) = client.auth_url(state: state_for(user, phone: phone), redirect_uri: return_url)

  # A screen of the coach app, such as "lessons/ID": https://coach.hicoach.app/#/lessons/ID.
  def self.app_link(path)
    base = ENV.fetch("COACH_APP_URL", "").strip.delete_suffix("/").presence || COACH_APP
    "#{base}/#/#{path}"
  end

  # The signed note that goes to Google and comes back: who is connecting, and the sign-in they did
  # it in (Identity::Access.stamp). It lasts 15 minutes.
  # "phone." in front says they started in the phone app ("phone.student." for a student, whose own
  # screen opens there); it stays outside the signature, so a note that has run out still leads back
  # there. Changing it changes only which of the two screens opens. "student." does the same for a
  # student in a browser.
  def self.state_for(user, phone: false)
    prefix = if phone then student?(user) ? STUDENT_PHONE_STATE : PHONE_STATE
    elsif student?(user) then STUDENT_STATE
    end
    "#{prefix}#{verifier.generate([ user.id, Identity::Access.stamp(user) ], purpose: :connect, expires_in: 15.minutes)}"
  end

  # Nobody for a note that has run out, or whose account has been switched off since
  # (Identity::Access), even if it is switched on again by now.
  def self.user_for(state)
    note = state.to_s.delete_prefix(STUDENT_PHONE_STATE).delete_prefix(PHONE_STATE).delete_prefix(STUDENT_STATE)
    id, stamp = verifier.verified(note, purpose: :connect)
    user = id && User.find_by(id: id)
    user unless user.nil? || Identity::Access.refused?(user) || Identity::Access.stamp(user) != stamp
  end

  def self.from_phone?(state) = state.to_s.start_with?(PHONE_STATE)
  def self.student_state?(state) = state.to_s.start_with?(STUDENT_STATE)

  def self.verifier = Rails.application.message_verifier("google_calendar")
end
