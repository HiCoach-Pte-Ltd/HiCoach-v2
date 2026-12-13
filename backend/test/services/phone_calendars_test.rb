require "test_helper"

# Apple Calendar on the iPhone beside the Google Calendar code (slice 9, piece 1): Google's paths ask
# for Google's connections only, so they never read, replace or end an iPhone's; one calendar at a
# time; and nothing moves while the v1 import runs. Sat 12 Dec 2026, 8:45 am.
class PhoneCalendarsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  PHONE = "iphone-7f3c2a91-made-up".freeze
  MAIN = GoogleCalendar::Fake::MAIN

  def now = t("2026-12-12 08:45")
  def daniel = users(:daniel)
  def google = calendar_connections(:daniel)
  def sign_in_of(user) = AllowlistedJwt.create!(user: user, jti: SecureRandom.uuid, exp: now + 30.days)
  def times(connection) = connection.calendar_busy_blocks.order(:starts_at).pluck(:starts_at, :ends_at)

  # An iPhone's connection beside Daniel's Google one, as only a race could leave it, with one busy time.
  def iphone_beside_google
    connection = CalendarConnection.create!(user: daniel, provider: "iphone", phone_id: PHONE, allowlisted_jwt: sign_in_of(daniel))
    PhoneCalendars.busy(daniel, phone_id: PHONE, spans: [ { "starts_at" => "2026-12-14T10:00:00+08:00", "ends_at" => "2026-12-14T11:00:00+08:00" } ], now: now)
    connection
  end

  def readable_google!
    google.update!(access_token: "acc", refresh_token: "ref", token_expires_at: t("2027-12-31 00:00"),
                   calendars: [ { "id" => MAIN, "name" => "Daniel", "main" => true } ], blocking_ids: [ MAIN ])
  end

  test "Google's read every 15 minutes replaces Google's busy times and leaves the iPhone's alone" do
    readable_google!
    iphone = iphone_beside_google
    with_google_calendar do |fake|
      fake.busy_times = { MAIN => [ GoogleCalendar::Span.new(starts_at: t("2026-12-16 18:00"), ends_at: t("2026-12-16 19:00")) ] }
      CalendarBusyJob.perform_now(now: now)
    end

    assert_equal [ [ t("2026-12-16 18:00"), t("2026-12-16 19:00") ] ], times(google)
    assert_equal [ [ t("2026-12-14 10:00"), t("2026-12-14 11:00") ] ], times(iphone.reload)
    assert_not iphone.access_lost?
  end

  test "with Google's keys set, a booking doesn't try to read an iPhone, which never loses its access" do
    google.destroy!
    iphone = CalendarConnection.create!(user: daniel, provider: "iphone", phone_id: PHONE, allowlisted_jwt: sign_in_of(daniel))
    with_google_calendar do |fake|
      GoogleCalendar::BusyNow.read(daniel, now: now)
      assert_empty fake.questions
    end
    assert_equal [ nil, nil ], [ iphone.reload.access_lost_at, iphone.busy_read_at ]
  end

  test "connecting Google Calendar turns Apple Calendar off, and its busy times go" do
    google.destroy!
    iphone = CalendarConnection.create!(user: daniel, provider: "iphone", phone_id: PHONE, allowlisted_jwt: sign_in_of(daniel))
    PhoneCalendars.busy(daniel, phone_id: PHONE, spans: [], now: now)
    with_google_calendar { assert_equal "connected", GoogleCalendar::Connect.new(daniel, code: "the-code", now: now).call }

    assert_equal [ "google" ], daniel.calendar_connections.pluck(:provider)
    assert_not CalendarConnection.exists?(iphone.id)
  end

  test "disconnecting Google Calendar leaves Apple Calendar as it is" do
    iphone = iphone_beside_google
    GoogleCalendar::Disconnect.new(daniel).call(now: now)

    assert_equal [ iphone.id ], daniel.calendar_connections.pluck(:id)
    assert_equal 1, times(iphone).size
  end

  test "Google's screens and the lesson writer leave an iPhone out" do
    google.destroy!
    calendar_connections(:lisa).destroy!
    CalendarConnection.create!(user: daniel, provider: "iphone", phone_id: PHONE, allowlisted_jwt: sign_in_of(daniel))
    lisa_phone = CalendarConnection.create!(user: users(:lisa), provider: "iphone", phone_id: PHONE, allowlisted_jwt: sign_in_of(users(:lisa)))

    page = Coach::CalendarPage.new(daniel).call
    assert_equal [ false, nil ], [ page[:connected], page[:google_account] ]
    assert_equal "not_connected", Student::CalendarPage.new(users(:lisa)).state
    assert_empty CalendarConnection.readable.where(user: [ daniel, users(:lisa) ])
    assert_equal [ lisa_phone.id ], CalendarConnection.with_busy_times.where(user: users(:lisa)).pluck(:id)
    with_google_calendar do
      assert_no_enqueued_jobs { GoogleCalendar::Events.changed(coach_profiles(:daniel).id, [ users(:lisa).id ]) }
    end
  end

  test "an iPhone's connection needs its phone and its sign-in, and a Google one its account" do
    assert_not CalendarConnection.new(user: daniel, provider: "iphone", phone_id: PHONE).valid?
    assert_not CalendarConnection.new(user: daniel, provider: "google").valid?
    assert_not CalendarConnection.new(user: daniel, provider: "outlook", google_account: "x@example").valid?
    assert_raises(ActiveRecord::CheckViolation) do
      CalendarConnection.transaction(requires_new: true) do
        CalendarConnection.insert_all!([ { user_id: daniel.id, provider: "iphone", phone_id: PHONE } ])
      end
    end
  end

  test "nothing is read or written while the v1 import runs" do
    sign_in = sign_in_of(users(:new_coach))
    PhoneCalendars.turn_on(sign_in, phone_id: PHONE, replace: false)
    spans = [ { "starts_at" => "2026-12-14T10:00:00+08:00", "ends_at" => "2026-12-14T11:00:00+08:00" } ]

    Import::V1::Quiet.during do
      assert_raises(Import::V1::Quiet::Reached) { PhoneCalendars.turn_on(sign_in, phone_id: PHONE, replace: true) }
      assert_raises(Import::V1::Quiet::Reached) { PhoneCalendars.busy(users(:new_coach), phone_id: PHONE, spans: spans, now: now) }
      assert_raises(Import::V1::Quiet::Reached) { PhoneCalendars.turn_off(users(:new_coach)) }
    end

    connection = users(:new_coach).calendar_connections.sole
    assert_equal [ nil, [] ], [ connection.busy_read_at, times(connection) ]
  end
end
