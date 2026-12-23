require "test_helper"

# The coach's Google Calendar is read again just before a booking is saved (spec, "The coach's Google
# Calendar"). Sat 12 Dec 2026 8:45 am: Daniel's Sun 13 Dec 9:00 am is free in HiCoach, but he has
# just put an appointment there in Google Calendar.
class GoogleCalendarBusyNowTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def connection = calendar_connections(:daniel)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    connection.update!(access_token: "acc", refresh_token: "ref", token_expires_at: t("2027-12-31 00:00"),
                       calendars: [ { "id" => "main", "name" => "Daniel" } ], blocking_ids: [ "main" ])
  end

  def book = Requests::Book.new(users(:marcus), coach, times: [ t("2026-12-13 09:00") ], now: now).call

  def with_appointment
    with_google_calendar do |google|
      google.busy_times = { "main" => [ GoogleCalendar::Span.new(starts_at: t("2026-12-13 09:00"), ends_at: t("2026-12-13 10:00")) ] }
      yield google
    end
  end

  test "a time made busy in Google Calendar a minute ago is refused" do
    with_appointment do
      assert_equal "slot_not_offered", assert_raises(Requests::Refused) { book }.code
    end
    assert_equal now, connection.reload.busy_read_at
    assert_equal [ t("2026-12-13 09:00") ], users(:daniel).calendar_busy_blocks.pluck(:starts_at)
  end

  test "read in the last minute: Google isn't asked again" do
    connection.update!(busy_read_at: now - 30.seconds)
    with_appointment { assert_equal 1, book.lessons.size }
  end

  test "Google not answering doesn't stop the booking: the times already held are used" do
    with_appointment do |google|
      google.down = true
      assert_equal 1, book.lessons.size
    end
  end

  test "Google being slow holds a booking up for 6 seconds at most" do
    with_appointment do |google|
      left = nil
      google.define_singleton_method(:busy) { |*, **| left = GoogleCalendar.seconds_left; raise GoogleCalendar::Unavailable, "slow" }
      assert_equal 1, book.lessons.size
      assert_in_delta 6, left, 1
    end
    assert_nil GoogleCalendar.seconds_left
  end

  # Google answers, but the person did something else meanwhile.
  def while_google_answers(google, &change)
    google.define_singleton_method(:busy) { |*given, **asked| change.call; super(*given, **asked) }
  end

  test "the coach disconnecting while Google is asked stops neither the booking nor the reading of other calendars" do
    with_appointment do |google|
      while_google_answers(google) { CalendarConnection.where(id: connection.id).delete_all }
      assert_equal 1, book.lessons.size
    end
    assert_empty CalendarBusyBlock.where(user: users(:daniel))
  end

  test "every 15 minutes: one person disconnecting meanwhile doesn't leave the others unread" do
    second = calendar_connections(:lisa)
    second.update!(access_token: "acc", refresh_token: "ref", token_expires_at: t("2027-12-31 00:00"),
                   calendars: [ { "id" => "hers" } ], blocking_ids: [ "hers" ])
    first, other = [ connection, second ].sort_by(&:id)
    with_appointment do |google|
      google.busy_times["hers"] = google.busy_times["main"]
      while_google_answers(google) { CalendarConnection.where(id: first.id).delete_all }
      CalendarBusyJob.perform_now(now: now)
    end
    assert_equal now, other.reload.busy_read_at
  end

  test "access lost, or other calendars ticked, while Google is asked: what it then says isn't kept" do
    kept = -> { connection.calendar_busy_blocks.where(starts_at: t("2026-12-13 09:00")) }
    with_appointment do |google|
      while_google_answers(google) { CalendarConnection.find(connection.id).update!(blocking_ids: []) }
      GoogleCalendar::BusyTimes.new(connection, now: now).call
      assert_empty kept.call

      connection.reload.update!(blocking_ids: [ "main" ])
      while_google_answers(google) { CalendarConnection.find(connection.id).lose_access!(now) }
      GoogleCalendar::BusyTimes.new(connection, now: now).call
      assert_empty kept.call
    end
  end

  test "asking to move a lesson, and another time for a skipped week, are refused for it too" do
    move = -> { Reschedules::Ask.new(users(:lisa), lessons(:chloe_dec_19), times: [ t("2026-12-13 09:00") ], now: now).call }
    week = SkippedWeeks.for_user(users(:lisa), now: now).find { _1.starts_at == t("2026-12-26 11:00") }
    again = -> { SkippedWeeks::Ask.new(users(:lisa), week, times: [ t("2026-12-13 09:00") ], now: now).call }
    with_appointment do
      [ move, again ].each do |ask|
        connection.reload.update!(busy_read_at: nil)
        users(:daniel).calendar_busy_blocks.delete_all
        assert_equal "slot_not_offered", assert_raises(Requests::Refused, &ask).code
      end
    end
  end
end
