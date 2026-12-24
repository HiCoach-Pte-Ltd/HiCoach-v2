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
  APP_PATH = "settings/calendar".freeze
  STUDENT_APP_PATH = "my/account/calendar".freeze
  COACH_APP = "https://coach.hicoach.app".freeze
  # A coach who started in the phone app goes to this page, which opens the app again at the coach's
  # calendar screen (PHONE_APP); a student goes to it with ?for=student, which opens the student's
  # (STUDENT_PHONE_APP). The app answers addresses starting com.app.hicoach://app (AndroidManifest.xml
  # and Info.plist) and opens only a calendar screen from them; they carry the result, or the code to finish with (finish_code).
  PHONE_PATH = "calendar/google/phone".freeze
  PHONE_APP = "com.app.hicoach://app/settings/calendar".freeze
  STUDENT_PHONE_APP = "com.app.hicoach://app/my/account/calendar".freeze
  PHONE_STATE = "phone.".freeze
  STUDENT_PHONE_STATE = "phone.student.".freeze
  # A student who started in a browser: a note that has run out names nobody, so this says where they
  # go back to when the browser isn't signed in either.
  STUDENT_STATE = "student.".freeze
  # connected_soon and connected_left: connected, in place of another Google account that the coming lessons
  # are still in (Disconnect#leave).
  RESULTS = %w[connected connected_soon connected_left cancelled not_allowed expired other_login unavailable].freeze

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
  # An event in the "HiCoach" calendar as Google has it now. status "cancelled": deleted. key: what HiCoach
  # wrote it for ("Lesson:<id>"), nil for an event the person added themself. repeats: the person made it
  # repeat (HiCoach never does). Google then lists each day of it as an event of its own, whose repeat_of is its id.
  Event = Data.define(:id, :status, :summary, :location, :description, :starts_at, :ends_at, :key, :repeats, :repeat_of) do
    def initialize(key: nil, repeats: false, repeat_of: nil, **) = super

    # Whether it is still as HiCoach wrote it (CalendarEvent#written).
    def same_as?(written)
      !repeats && summary.to_s == written["summary"].to_s && location.to_s == written["location"].to_s &&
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

  # Google has at most this many seconds, for everything asked in the block, before it is Unavailable: for
  # when a person is waiting (BusyNow). Outside it each question has its own, longer limit.
  def self.within(seconds)
    ActiveSupport::IsolatedExecutionState[:google_calendar_until] = clock + seconds
    yield
  ensure
    ActiveSupport::IsolatedExecutionState[:google_calendar_until] = nil
  end

  def self.seconds_left = ActiveSupport::IsolatedExecutionState[:google_calendar_until]&.then { _1 - clock }
  def self.clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  private_class_method :clock

  def self.build
    id = ENV["GOOGLE_CALENDAR_CLIENT_ID"].presence
    secret = ENV["GOOGLE_CALENDAR_CLIENT_SECRET"].presence
    return nil unless id && secret

    Google.new(client_id: id, client_secret: secret)
  end

  def self.return_url = WebAddress.url(RETURN_PATH)

  # COACH_APP_URL is the coach app's address; coach.hicoach.app without it. With a finish_code, that goes
  # instead of the result, here and below.
  def self.app_url(result, student: false, finish_code: nil)
    "#{app_link(student ? STUDENT_APP_PATH : APP_PATH)}?#{answer(result, finish_code)}"
  end

  # The same screen in the phone app, or the student's.
  def self.phone_url(result, student: false, finish_code: nil)
    "#{student ? STUDENT_PHONE_APP : PHONE_APP}?#{answer(result, finish_code)}"
  end

  # The page that opens the phone app again, for a note made there (from_phone?).
  def self.phone_page(result, state, finish_code: nil)
    "/#{PHONE_PATH}?#{answer(result, finish_code)}#{'&for=student' if state.to_s.start_with?(STUDENT_PHONE_STATE)}"
  end

  def self.answer(result, finish_code) = finish_code ? { finish_code: finish_code }.to_query : "calendar=#{result}"
  private_class_method :answer

  # Who goes back to a student's screen: anyone without a coach profile. A coach goes to the coach's,
  # wherever they started.
  def self.student?(user) = user.coach_profile.nil?

  # Google's page where the person says yes; Google then sends them to return_url with the note.
  def self.connect_url(user, phone: false, web: false)
    client.auth_url(state: state_for(user, phone: phone, web: web), redirect_uri: return_url)
  end

  # The coach app in a browser: https://coach.hicoach.app.
  def self.app_address = ENV.fetch("COACH_APP_URL", "").strip.delete_suffix("/").presence || COACH_APP

  # A screen of it, such as "lessons/ID": https://coach.hicoach.app/#/lessons/ID.
  def self.app_link(path) = "#{app_address}/#/#{path}"

  # The signed note that goes to Google and comes back: who is connecting, and the sign-in they did
  # it in (Identity::Access.stamp). It lasts 15 minutes.
  # "phone." in front says they started in the phone app ("phone.student." for a student, whose own
  # screen opens there); it stays outside the signature, so a note that has run out still leads back
  # there. Changing it changes only which of the two screens opens. "student." does the same for a
  # student in a browser.
  # web: they started on hicoach.app, where the browser's own sign-in says who is back. This is inside
  # the signature: a note from the app is finished only by the app (finish).
  def self.state_for(user, phone: false, web: false)
    prefix = if phone then student?(user) ? STUDENT_PHONE_STATE : PHONE_STATE
    elsif student?(user) then STUDENT_STATE
    end
    "#{prefix}#{verifier.generate([ user.id, Identity::Access.stamp(user) ], purpose: purpose(web), expires_in: 15.minutes)}"
  end

  # Nobody for a note that has run out, or whose account has been switched off since
  # (Identity::Access), even if it is switched on again by now. web: as in state_for.
  def self.user_for(state, web: false)
    note = state.to_s.delete_prefix(STUDENT_PHONE_STATE).delete_prefix(PHONE_STATE).delete_prefix(STUDENT_STATE)
    id, stamp = verifier.verified(note, purpose: purpose(web))
    user = id && User.find_by(id: id)
    user unless user.nil? || Identity::Access.refused?(user) || Identity::Access.stamp(user) != stamp
  end

  # Google's page can be opened by someone other than whoever asked for it, so for a note from the app
  # Google's answer connects nothing where it lands. It goes on to the app, sealed, and the app sends it
  # back with its sign-in (POST /api/v1/calendar/google/finish).
  def self.finish_code(state, code) = sealer.encrypt_and_sign([ state, code ], purpose: :finish)

  # Connects the calendar for the person signed in where Google's answer came back, when they are the one
  # who asked. A result, as RESULTS. Sent again (the page reloaded), it answers the same (connect).
  def self.finish(user, finish_code, now:)
    return "unavailable" unless on?

    state, code = sealer.decrypt_and_verify(finish_code.to_s, purpose: :finish)
    starter = user_for(state)
    return "expired" unless starter
    return "other_login" unless starter == user

    connect(user, code: code, now: now)
  rescue ActiveSupport::MessageEncryptor::InvalidMessage
    "expired"
  end

  CONNECTING = "connecting".freeze
  # How long a page loaded again waits for the first.
  CONNECT_WAIT = 20.seconds

  # Connects with Google's code, which Google takes once: the page loaded again answers as the first time, and
  # waits for it while it is still going. A result, as RESULTS.
  def self.connect(user, code:, now:)
    key = "google_calendar/connect/#{Digest::SHA256.hexdigest("#{user.id}/#{code}")}"
    return result_of_first(key) unless Rails.cache.write(key, CONNECTING, unless_exist: true, expires_in: 15.minutes)

    begin
      result = Connect.new(user, code: code, now: now).call
    ensure
      result ? Rails.cache.write(key, result, expires_in: 15.minutes) : Rails.cache.delete(key)
    end
    result
  end

  def self.result_of_first(key)
    until_when = clock + CONNECT_WAIT
    sleep 0.25 while Rails.cache.read(key) == CONNECTING && clock < until_when
    result = Rails.cache.read(key)
    RESULTS.include?(result) ? result : "unavailable"
  end
  private_class_method :result_of_first

  def self.from_phone?(state) = state.to_s.start_with?(PHONE_STATE)
  def self.student_state?(state) = state.to_s.start_with?(STUDENT_STATE)

  def self.verifier = Rails.application.message_verifier("google_calendar")

  def self.purpose(web) = web ? :connect_web : :connect
  private_class_method :purpose

  def self.sealer
    secret = Rails.application.key_generator.generate_key("google calendar finish", ActiveSupport::MessageEncryptor.key_len)
    ActiveSupport::MessageEncryptor.new(secret, url_safe: true)
  end
  private_class_method :sealer
end
