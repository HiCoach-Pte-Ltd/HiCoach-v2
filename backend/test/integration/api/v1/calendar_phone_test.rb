require "test_helper"

# Apple Calendar on the iPhone (slice 9, piece 1; spec, "Google Calendar sync", "Slice 9's choices"):
# turning it on for a sign-in's phone, the busy times the phone sends, and turning it off.
# Sat 12 Dec 2026, 8:45 am. Daniel and Lisa have the sample Google connections (no tokens); the new
# coach has none, and Marcus books. Google's keys are not set: nothing here needs them.
class Api::V1::CalendarPhoneTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  PHONE = "iphone-7f3c2a91-made-up".freeze
  OTHER_PHONE = "iphone-0b5d44e2-made-up".freeze

  def now = t("2026-12-12 08:45")
  def at_sample_time(&) = travel_to(now, &)
  def coach = coach_profiles(:daniel)
  def body = response.parsed_body

  setup { CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000) }

  def turn_on(token, phone_id: PHONE, replace: nil)
    put "/api/v1/calendar/phone", params: { phone_id: phone_id, replace: replace }.compact, headers: bearer(token), as: :json
  end

  def send_busy(token, spans, phone_id: PHONE)
    at_sample_time { put "/api/v1/calendar/phone/busy", params: { phone_id: phone_id, spans: spans }, headers: bearer(token), as: :json }
  end

  def turn_off(token)
    delete "/api/v1/calendar/phone", headers: bearer(token)
  end

  def span(from, to) = { starts_at: t(from).iso8601, ends_at: t(to).iso8601 }
  def busy_of(name) = users(name).calendar_busy_blocks.order(:starts_at).pluck(:starts_at, :ends_at)

  # The one notice that Apple Calendar is off: its side, title, words and the screen it opens.
  def told_off(name)
    notice = Notification.where(user: users(name), kind: "calendar_access_lost").sole
    [ notice.side, notice.title, notice.body, Push::Words.for(notice).address ]
  end

  def assert_error(status, code)
    assert_equal [ status, code ], [ response.status, body.dig("error", "code") ]
  end

  # Daniel, signed in on his iPhone, with Apple Calendar on in place of his Google Calendar.
  def daniel_on_iphone
    token = sign_in(:daniel)
    turn_on(token, replace: true)
    assert_response :ok
    token
  end

  def book(time) = Requests::Book.new(users(:marcus), coach, times: [ t(time) ], now: now).call

  test "turning it on for a login with nothing connected: one row, for this sign-in, with no busy times yet" do
    token = sign_in(:new_coach)
    turn_on(token)

    assert_response :ok
    assert_equal({ "phone_calendar" => { "busy_read_at" => nil }, "notice" => nil }, body)
    connection = users(:new_coach).calendar_connections.sole
    assert_equal [ "iphone", PHONE, users(:new_coach).allowlisted_jwts.sole.id, nil ],
                 [ connection.provider, connection.phone_id, connection.allowlisted_jwt_id, connection.google_account ]
  end

  test "sent twice, it keeps one row and the busy times already sent" do
    token = sign_in(:new_coach)
    turn_on(token)
    send_busy(token, [ span("2026-12-14 10:00", "2026-12-14 11:00") ])
    turn_on(token)

    assert_response :ok
    assert_equal 1, users(:new_coach).calendar_connections.count
    assert_equal [ [ t("2026-12-14 10:00"), t("2026-12-14 11:00") ] ], busy_of(:new_coach)
  end

  test "with Google Calendar connected it is refused, and with replace Google is disconnected first" do
    token = sign_in(:daniel)
    turn_on(token)

    assert_error 409, "calendar_other_on"
    assert_equal PhoneCalendars::GOOGLE_ON, body.dig("error", "message")
    assert_equal [ "google" ], users(:daniel).calendar_connections.pluck(:provider)
    assert_equal 1, busy_of(:daniel).size

    turn_on(token, replace: true)

    assert_response :ok
    assert_equal [ "iphone" ], users(:daniel).calendar_connections.pluck(:provider)
    assert_empty busy_of(:daniel), "Google's busy times went with Google"
  end

  test "in place of Google Calendar while Google is down, it says the lessons may still be there" do
    travel_to now
    connection = calendar_connections(:daniel)
    connection.update!(access_token: "acc", refresh_token: "ref", token_expires_at: 1.year.from_now)
    token = sign_in(:daniel)
    with_google_calendar do |google|
      GoogleCalendar::WriteLessons.new(connection, now: now).call
      google.down = true
      turn_on(token, replace: true)
    end
    assert_response :ok
    assert_equal "Apple Calendar is on, but your coming lessons may still be in Google Calendar too. To remove them, delete the calendar " \
                 "called HiCoach in Google Calendar.", body["notice"]
    assert_equal [ "iphone" ], users(:daniel).calendar_connections.pluck(:provider)
  end

  test "another iPhone of the same person takes it over only with replace, and the first one's busy times go" do
    first = sign_in(:new_coach)
    turn_on(first)
    send_busy(first, [ span("2026-12-14 10:00", "2026-12-14 11:00") ])
    second = sign_in(:new_coach)

    turn_on(second, phone_id: OTHER_PHONE)
    assert_error 409, "calendar_other_on"
    assert_equal PhoneCalendars::OTHER_IPHONE, body.dig("error", "message")
    assert_equal [ PHONE ], users(:new_coach).calendar_connections.pluck(:phone_id)

    turn_on(second, phone_id: OTHER_PHONE, replace: true)
    assert_response :ok
    connection = users(:new_coach).calendar_connections.sole
    assert_equal [ OTHER_PHONE, users(:new_coach).allowlisted_jwts.find_by!(jti: JWT.decode(second, nil, false).first["jti"]).id ],
                 [ connection.phone_id, connection.allowlisted_jwt_id ]
    assert_empty busy_of(:new_coach)
  end

  test "busy times replace the ones sent before, from now on, and the same request twice gives the same rows" do
    token = sign_in(:new_coach)
    turn_on(token)
    send_busy(token, [ span("2026-12-14 10:00", "2026-12-14 11:00"), span("2026-12-15 10:00", "2026-12-15 11:00") ])
    2.times do
      send_busy(token, [ span("2026-12-12 08:00", "2026-12-12 09:30"), span("2026-12-16 18:00", "2026-12-16 19:00") ])
      assert_response :ok
      assert_equal({ "phone_calendar" => { "busy_read_at" => now.iso8601 } }, body)
    end

    assert_equal [ [ t("2026-12-12 08:00"), t("2026-12-12 09:30") ], [ t("2026-12-16 18:00"), t("2026-12-16 19:00") ] ], busy_of(:new_coach)
    assert_equal now, users(:new_coach).calendar_connections.sole.busy_read_at
  end

  test "a span that has ended is not kept, and an empty list clears the busy times to come" do
    token = sign_in(:new_coach)
    turn_on(token)
    send_busy(token, [ span("2026-12-12 07:00", "2026-12-12 08:00"), span("2026-12-14 10:00", "2026-12-14 11:00") ])
    assert_equal [ [ t("2026-12-14 10:00"), t("2026-12-14 11:00") ] ], busy_of(:new_coach)

    send_busy(token, [])
    assert_response :ok
    assert_empty busy_of(:new_coach)
  end

  test "Daniel's iPhone busy times block a booking and show on Schedule, and turning it off frees the time" do
    token = daniel_on_iphone
    send_busy(token, [ span("2026-12-15 19:00", "2026-12-15 20:00") ])

    at_sample_time { get "/api/v1/coach/schedule", params: { from: "2026-12-14", to: "2026-12-20" }, headers: bearer(token) }
    assert_equal [ { "starts_at" => "2026-12-15T19:00:00+08:00", "ends_at" => "2026-12-15T20:00:00+08:00" } ], body["busy"]
    assert_equal "slot_not_offered", assert_raises(Requests::Refused) { book("2026-12-15 19:00") }.code

    turn_off(token)
    assert_response :no_content
    assert_equal 1, book("2026-12-15 19:00").lessons.size
  end

  test "Daniel's iPhone busy times warn on a lesson link" do
    token = daniel_on_iphone
    send_busy(token, [ span("2026-12-16 08:00", "2026-12-16 09:00") ])

    at_sample_time do
      get "/api/v1/coach/lesson_links/check", params: { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60 }, headers: bearer(token)
    end
    assert_response :ok
    assert_equal [ "Your calendar is busy then." ], body["warnings"]
  end

  test "Lisa's iPhone busy times show as Busy for you on Daniel's booking page, in the app and on hicoach.app" do
    token = sign_in(:lisa)
    turn_on(token, replace: true)
    send_busy(token, [ span("2026-12-13 09:15", "2026-12-13 09:45") ])

    at_sample_time { get "/api/v1/student/coaches/daniel-reyes/booking", headers: bearer(token) }
    assert_response :ok
    starts = body["days"].flat_map { |day| day["parts"].flat_map { _1["starts"] } }
    assert_equal [ "2026-12-13T09:00:00+08:00" ], starts.select { _1["busy"] }.pluck("starts_at")
    assert body["busy_line"].present?

    at_sample_time do
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/daniel-reyes" }
      get "/daniel-reyes"
    end
    assert_equal 1, response.body.scan("web-time web-time-busy").size
  end

  test "turning it off removes the busy times at once, from any sign-in of the login; a second time is not found" do
    turn_on(phone = sign_in(:new_coach))
    send_busy(phone, [ span("2026-12-14 10:00", "2026-12-14 11:00") ])

    turn_off(sign_in(:new_coach))
    assert_response :no_content
    assert_empty users(:new_coach).calendar_connections
    assert_empty CalendarBusyBlock.where(user: users(:new_coach))

    turn_off(phone)
    assert_error 404, "not_found"
  end

  test "a stranger can't turn it off or send busy times for it" do
    turn_on(sign_in(:new_coach))
    daniel = sign_in(:daniel)

    turn_off(daniel)
    assert_error 404, "not_found"
    send_busy(daniel, [ span("2026-12-14 10:00", "2026-12-14 11:00") ])
    assert_error 404, "not_found"

    assert_equal [ PHONE ], users(:new_coach).calendar_connections.pluck(:phone_id)
    assert_empty busy_of(:new_coach)
    assert_equal 1, busy_of(:daniel).size, "only the fixture's Google busy time"
  end

  test "busy times for a phone that isn't on are not found" do
    token = sign_in(:new_coach)
    send_busy(token, [])
    assert_error 404, "not_found"
  end

  test "signing out ends it, and its busy times with it" do
    token = sign_in(:new_coach)
    turn_on(token)
    send_busy(token, [ span("2026-12-14 10:00", "2026-12-14 11:00") ])

    delete "/api/v1/session", headers: bearer(token)

    assert_response :no_content
    assert_empty users(:new_coach).calendar_connections
    assert_empty CalendarBusyBlock.where(user: users(:new_coach))
    assert_empty Notification.where(kind: "calendar_access_lost"), "they signed out themself"
  end

  test "switching the account off ends it, and its busy times with it" do
    token = sign_in(:new_coach)
    turn_on(token)
    send_busy(token, [ span("2026-12-14 10:00", "2026-12-14 11:00") ])

    Admin::AccountSwitches.off(users(:new_coach), reason: "Asked to be shut out", by: users(:nina), now: Time.current)

    assert_empty users(:new_coach).calendar_connections
    assert_empty CalendarBusyBlock.where(user: users(:new_coach))
    turn_on(token)
    assert_error 401, "account_switched_off"
    send_busy(token, [])
    assert_error 401, "account_switched_off"
    turn_off(token)
    assert_error 401, "account_switched_off"
  end

  test "switched on again, they are told once that it is off; not while the account is off, by email, or when it wasn't on" do
    coach_user, nina = users(:new_coach), users(:nina)
    told = -> { Notification.where(user: coach_user, kind: "calendar_access_lost").count }
    turn_on(sign_in(:new_coach))
    Admin::AccountSwitches.off(coach_user, reason: "Asked to be shut out", by: nina, now: now)
    assert_equal 0, told.call

    assert_no_emails { perform_enqueued_jobs { Admin::AccountSwitches.on(coach_user, by: nina, now: now + 1.hour) } }
    assert_equal [ "coach", "Apple Calendar is off",
                   "Your iPhone was signed out of HiCoach. Busy times there no longer block bookings, and new lessons don't go into it. " \
                   "Turn it on again on your iPhone to fix this.", "/settings/calendar" ], told_off(:new_coach)

    # They didn't turn it on again: the next time says nothing.
    Admin::AccountSwitches.off(coach_user, reason: "Asked again", by: nina, now: now + 2.hours)
    Admin::AccountSwitches.on(coach_user, by: nina, now: now + 3.hours)
    assert_equal 1, told.call
  end

  test "the sweep of sign-ins whose 30 days have run out ends it" do
    travel_to(t("2026-11-10 09:00")) { turn_on(sign_in(:new_coach)) }

    travel_to(t("2026-12-10 09:01")) { 2.times { AllowlistedJwt.sweep } }

    assert_empty users(:new_coach).calendar_connections
    assert_equal [ "coach", "Apple Calendar is off",
                   "Your iPhone was signed out of HiCoach. Busy times there no longer block bookings, and new lessons don't go into it. " \
                   "Turn it on again on your iPhone to fix this.", "/settings/calendar" ], told_off(:new_coach)
  end

  test "signing in again after the 30 days, before the night: it is off and they are told, not on another iPhone" do
    travel_to(t("2026-11-10 09:00")) { turn_on(sign_in(:lisa), replace: true) }

    travel_to(t("2026-12-10 09:01")) do
      get "/api/v1/student/calendar", headers: bearer(sign_in(:lisa))
      assert_equal [ false, nil ], body["apple"].values_at("on", "other_iphone")
      assert_equal [ "student", "Apple Calendar is off",
                     "Your iPhone was signed out of HiCoach. \"Busy for you\" no longer shows when you book, and new lessons don't go into it. " \
                     "Turn it on again on your iPhone to fix this.", "/my/account/calendar" ], told_off(:lisa)
    end
  end

  test "a coach whose iPhone has sent nothing for 3 days is told once, and again only after it sent and went quiet again" do
    token = daniel_on_iphone
    send_busy(token, [])
    told = -> { Notification.where(user: users(:daniel), kind: "calendar_quiet").order(:created_at) }
    mornings = ->(days) { days.each { |day| travel_to(t("2026-12-#{day} 10:23")) { PhoneCalendars.tell_quiet } } }

    mornings.call(13..14)
    assert_empty told.call
    mornings.call(15..20)
    assert_equal [ "coach", "Open HiCoach on your iPhone",
                   "Your iPhone last sent your busy times on Sat 12 Dec. Times you've added to its calendar since can still be booked. " \
                   "Open HiCoach there, then check under Calendar that they were sent today.", "/settings/calendar" ],
                 told.call.sole.then { [ _1.side, _1.title, _1.body, Push::Words.for(_1).address ] }

    users(:daniel).calendar_connections.sole.update!(busy_read_at: t("2026-12-21 09:00"))
    mornings.call(22..25)
    assert_equal 2, told.call.count
  end

  test "a student's iPhone going quiet tells nobody" do
    turn_on(sign_in(:lisa), replace: true)
    users(:lisa).calendar_connections.sole.update!(busy_read_at: now - 4.days)
    PhoneCalendars.tell_quiet(now: now)
    assert_empty Notification.where(kind: "calendar_quiet")
  end

  test "input the app should never send is refused, says what is wrong, and changes nothing" do
    token = sign_in(:new_coach)
    {
      { phone_id: nil } => "phone_id",
      { phone_id: "short" } => "phone_id",
      { phone_id: "has a space in it" } => "phone_id",
      { phone_id: "x" * 101 } => "phone_id",
      { phone_id: { "a" => "b" } } => "phone_id",
      { replace: "yes" } => "replace"
    }.each do |bad, field|
      put "/api/v1/calendar/phone", params: { phone_id: PHONE }.merge(bad), headers: bearer(token), as: :json
      assert_error 422, "invalid_phone_calendar"
      assert_match(/#{field}/, body.dig("error", "message"), bad.inspect)
    end
    assert_empty users(:new_coach).calendar_connections

    turn_on(token)
    send_busy(token, [ span("2026-12-14 10:00", "2026-12-14 11:00") ])
    good = span("2026-12-15 10:00", "2026-12-15 11:00")
    {
      nil => "spans",
      "2026-12-15T10:00:00+08:00" => "spans",
      [ good ] * 2_001 => "2,000",
      [ good, good.merge(title: "Dentist") ] => "nothing else",
      [ { starts_at: good[:starts_at] } ] => "nothing else",
      [ "10:00" ] => "nothing else",
      [ good.merge(ends_at: "tomorrow") ] => "ISO 8601",
      [ good.merge(ends_at: 1_765_800_000) ] => "ISO 8601",
      [ span("2026-12-15 11:00", "2026-12-15 10:00") ] => "14 days",
      [ span("2026-12-15 10:00", "2026-12-15 10:00") ] => "14 days",
      [ span("2026-12-15 10:00", "2026-12-29 10:01") ] => "14 days"
    }.each do |spans, words|
      send_busy(token, spans)
      assert_error 422, "invalid_phone_calendar"
      assert_includes body.dig("error", "message"), words, spans.inspect.first(80)
      assert_not_includes response.body, "Dentist"
    end
    assert_equal [ [ t("2026-12-14 10:00"), t("2026-12-14 11:00") ] ], busy_of(:new_coach)
  end

  test "spans are cut to the window, from a day ago to a day past the 12 weeks, and ones outside it are left out" do
    token = sign_in(:new_coach)
    turn_on(token)
    send_busy(token, [ span("2026-12-10 10:00", "2026-12-12 10:00"),   # going on now, began before the window
                       span("2026-12-20 09:00", "2026-12-23 09:00"),   # a three-day camp
                       span("2027-03-06 10:00", "2027-03-08 10:00"),   # runs past the window
                       span("2026-12-01 10:00", "2026-12-01 11:00"),   # wholly before it
                       span("2027-03-10 10:00", "2027-03-10 11:00") ]) # wholly after it

    assert_response :ok
    assert_equal [ [ t("2026-12-11 08:45"), t("2026-12-12 10:00") ], [ t("2026-12-20 09:00"), t("2026-12-23 09:00") ],
                   [ t("2027-03-06 10:00"), t("2027-03-07 08:45") ] ], busy_of(:new_coach)
  end

  test "busy times come only from the sign-in that turned it on; another sign-in turns it on again first, which moves it" do
    first = sign_in(:new_coach)
    turn_on(first)
    send_busy(first, [ span("2026-12-14 10:00", "2026-12-14 11:00") ])
    second = sign_in(:new_coach)

    send_busy(second, [])
    assert_error 404, "not_found"

    turn_on(second)
    assert_response :ok
    assert_equal 1, busy_of(:new_coach).size, "the same phone keeps its busy times"
    send_busy(first, [])
    assert_error 404, "not_found"
    send_busy(second, [])
    assert_response :ok
  end

  test "a password change ends it, and its busy times with it" do
    token = sign_in(:new_coach)
    turn_on(token)
    send_busy(token, [ span("2026-12-14 10:00", "2026-12-14 11:00") ])
    perform_enqueued_jobs { post "/api/v1/password_resets", params: { email: users(:new_coach).email }, as: :json }
    code = ActionMailer::Base.deliveries.last.text_part.body.to_s[/^\d{8}$/]

    post "/api/v1/password_resets/finish", params: { email: users(:new_coach).email, code: code, password: "new-horse-battery" }, as: :json

    assert_response :created
    assert_empty users(:new_coach).calendar_connections
    assert_empty CalendarBusyBlock.where(user: users(:new_coach))
    assert_equal "Apple Calendar is off", told_off(:new_coach).second
  end

  test "\"Change password\" on another phone or on hicoach.app ends it, and they are told; on this iPhone it stays on" do
    changes = {
      "this iPhone" => ->(iphone, **typed) { post "/api/v1/me/password", params: typed, headers: bearer(iphone), as: :json },
      "another phone" => ->(_, **typed) { post "/api/v1/me/password", params: typed, headers: bearer(sign_in(:new_coach, password: typed[:current_password])), as: :json },
      "hicoach.app" => lambda do |_, **typed|
        post "/auth/password", params: { email: users(:new_coach).email, password: typed[:current_password], return_to: "/account" }
        post "/account/password", params: typed
      end
    }
    old = "correct-horse"
    changes.each_with_index do |(where, change), i|
      Notification.where(user: users(:new_coach)).delete_all
      iphone = sign_in(:new_coach, password: old)
      turn_on(iphone)
      assert_response :ok
      send_busy(iphone, [ span("2026-12-14 10:00", "2026-12-14 11:00") ])

      change.call(iphone, current_password: old, password: "new-horse-battery-#{i}")
      assert users(:new_coach).reload.valid_password?(old = "new-horse-battery-#{i}"), where

      if where == "this iPhone"
        assert_equal 1, busy_of(:new_coach).size
        assert_empty Notification.where(user: users(:new_coach), kind: "calendar_access_lost")
      else
        assert_empty users(:new_coach).calendar_connections, where
        assert_empty busy_of(:new_coach), where
        assert_equal [ "Apple Calendar is off" ], Notification.where(user: users(:new_coach), kind: "calendar_access_lost").map(&:title), where
      end
    end
  end

  test "signing out ends it even when it has events in its HiCoach calendar" do
    token = sign_in(:new_coach)
    turn_on(token)
    connection = users(:new_coach).calendar_connections.sole
    event = CalendarEvent.create!(calendar_connection: connection, record_type: "Lesson", record_id: SecureRandom.uuid,
                                  google_event_id: "hicoach-key-made-up", written: {})

    delete "/api/v1/session", headers: bearer(token)

    assert_response :no_content
    assert_not CalendarConnection.exists?(connection.id)
    assert_not CalendarEvent.exists?(event.id)
  end

  test "signed out, every one is refused" do
    turn_on("not-a-token")
    assert_error 401, "unauthorized"
    send_busy("not-a-token", [])
    assert_error 401, "unauthorized"
    turn_off("not-a-token")
    assert_error 401, "unauthorized"
  end

  test "a sign-in that ends while it is being turned on is told to sign in, and nothing is kept" do
    token = sign_in(:new_coach)
    real = PhoneCalendars.method(:turn_on)
    signed_out_meanwhile = lambda do |sign_in, **rest|
      AllowlistedJwt.where(id: sign_in.id).delete_all
      real.call(sign_in, **rest)
    end
    PhoneCalendars.stub(:turn_on, signed_out_meanwhile) { turn_on(token) }

    assert_error 401, "unauthorized"
    assert_empty users(:new_coach).calendar_connections
  end

  test "the logs hide the busy times" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal({ "spans" => "[FILTERED]", "phone_id" => PHONE }, filter.filter("spans" => [ { "starts_at" => "x" } ], "phone_id" => PHONE))
  end
end
