require "test_helper"

# A coach's own calendar over two weeks (spec, "Google Calendar sync"): what a student can still book, and what stands
# in the coach's calendar, as they connect, change things at Google, disconnect and connect again.
class CalendarTwoWeeksTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  MAIN = GoogleCalendar::Fake::MAIN
  FAMILY = "family@group.calendar.example".freeze

  def daniel = users(:daniel)
  def now = t("2026-12-16 11:20")
  def span(from, to) = GoogleCalendar::Span.new(starts_at: t(from), ends_at: t(to))
  def connect(at = now) = GoogleCalendar::Connect.new(daniel, code: "the-code", now: at).call
  def connection = daniel.calendar_connections.sole
  def busy = daniel.calendar_busy_blocks.where("ends_at > ?", now).order(:starts_at).map { [ _1.starts_at, _1.ends_at ] }

  # What the 15-minute round does.
  def round(at = now)
    travel_to(at) do
      CalendarBusyJob.perform_now(now: at)
      perform_enqueued_jobs(only: CalendarEventsJob)
    end
  end

  # The starts a student can pick on that day, as "17:30".
  def starts(day)
    Student::BookingPage.new(daniel.coach_profile, nil, now: now).days.find { _1.number == day.to_s }
                        .parts.flat_map(&:starts).select(&:free).map { Time.iso8601(_1.value).in_time_zone.strftime("%-H:%M") }
  end

  test "all day, every week, across midnight, and in a calendar that isn't ticked: only the hours it takes can't be booked" do
    with_google_calendar do |google|
      connect
      before = [ 17, 19, 22 ].to_h { [ _1, starts(_1) ] }
      assert_equal %w[17:00 19:00 19:30 20:00], before[17]

      google.busy_times = {
        MAIN => [ span("2026-12-17 00:00", "2026-12-18 00:00"), span("2026-12-18 21:30", "2026-12-19 09:30"),
                  span("2026-12-22 18:00", "2026-12-22 19:00"), span("2026-12-29 18:00", "2026-12-29 19:00") ],
        FAMILY => [ span("2026-12-20 00:00", "2026-12-21 00:00") ]
      }
      round
      assert_empty starts(17)
      assert_equal before[19].reject { Time.zone.parse(_1).hour < 9 || _1 == "9:00" }, starts(19)
      assert_equal %w[17:00 19:00 19:30 20:00], starts(22)
      assert_equal starts(22), starts(29)
      assert_not_empty starts(20), "the family calendar isn't ticked"

      google.busy_times = {}
      round(now + 15.minutes)
      assert_equal before, [ 17, 19, 22 ].to_h { [ _1, starts(_1) ] }
    end
  end

  test "the coach's own event moved into a booked lesson leaves the lesson as it is" do
    with_google_calendar do |google|
      connect
      lesson = Lesson.where(coach_profile: daniel.coach_profile, status: "confirmed").where("starts_at > ?", now).order(:starts_at).first
      google.busy_times = { MAIN => [ GoogleCalendar::Span.new(starts_at: lesson.starts_at + 15.minutes, ends_at: lesson.ends_at + 30.minutes) ] }
      assert_no_changes -> { lesson.reload.attributes } do
        round
      end
    end
  end

  test "each lesson stands in the calendar once, also after disconnecting and connecting again, and none after disconnecting" do
    with_google_calendar do |google|
      connect
      round
      ours = google.titles(connection.hicoach_calendar_id)
      assert_not_empty ours

      assert_equal "gone", GoogleCalendar::Disconnect.new(daniel).call(now: now)
      assert_empty google.made.values.flat_map(&:values)
      assert_empty busy

      connect
      round
      assert_equal [ ours ], google.made.keys.map { google.titles(_1) }

      connection.lose_access!(now)
      connect
      round
      assert_equal [ ours ], google.made.keys.map { google.titles(_1) }
    end
  end

  test "disconnecting while lessons are being written leaves none behind" do
    with_google_calendar do |google|
      connect
      insert = google.method(:insert_event)
      said = nil
      coach = daniel
      google.define_singleton_method(:insert_event) do |*args|
        id = insert.call(*args)
        said ||= GoogleCalendar::Disconnect.new(coach).call if made.values.sum(&:size) == 2
        id
      end
      travel_to(now) { CalendarEventsJob.perform_now(connection.id) }
      assert_equal "gone", said
      assert_empty google.made.values.flat_map(&:values)
      assert_equal 0, CalendarEvent.count
    end
  end

  test "Google stopped HiCoach's access: connecting the same account again keeps the ticks, also with none ticked" do
    with_google_calendar do
      connect
      [ [ MAIN, FAMILY ], [] ].each do |ticked|
        connection.update!(blocking_ids: ticked)
        connection.lose_access!(now)
        connect
        assert_equal ticked, connection.blocking_ids
      end
    end
  end

  test "a calendar made, renamed or deleted at Google shows that way after the next round" do
    with_google_calendar do |google|
      connect
      connection.update!(blocking_ids: [ FAMILY ])
      google.calendar_list = [ google.calendar_list.first, GoogleCalendar::Calendar.new(id: FAMILY, name: "Home", main: false),
                               GoogleCalendar::Calendar.new(id: "club", name: "Club", main: false) ]
      round
      assert_equal [ "Daniel Reyes", "Home", "Club" ], connection.calendars.map { _1["name"] }
      assert_equal [ FAMILY ], connection.blocking_ids

      google.calendar_list = google.calendar_list.reject { _1.id == FAMILY }
      round(now + 15.minutes)
      assert_equal [ "Daniel Reyes", "Club" ], connection.calendars.map { _1["name"] }
      assert_equal [ MAIN ], connection.blocking_ids, "with every ticked calendar gone, the main one blocks again"
    end
  end

  test "the HiCoach calendar given another name isn't offered as one that blocks lesson times" do
    with_google_calendar do |google|
      connect
      round
      ours = connection.hicoach_calendar_id
      calendars = google.method(:calendars)
      google.define_singleton_method(:calendars) { |token| calendars.call(token).map { _1.id == ours ? _1.with(name: "Tennis", hicoach: false) : _1 } }
      round(now + 15.minutes)
      connect(now + 20.minutes)
      assert_equal [ "Daniel Reyes", "Family" ], connection.calendars.map { _1["name"] }
      assert_equal ours, connection.hicoach_calendar_id
    end
  end

  test "a time that was going on when Google was read again keeps its beginning, which is over" do
    with_google_calendar do |google|
      connect
      google.busy_times = { MAIN => [ span("2026-12-16 12:00", "2026-12-16 15:00") ] }
      round
      # Google may leave out or cut what is over.
      google.busy_times = { MAIN => [ span("2026-12-16 13:00", "2026-12-16 15:30") ] }
      round(t("2026-12-16 13:05"))
      assert_equal [ [ t("2026-12-16 12:00"), t("2026-12-16 15:30") ] ], busy

      google.busy_times = {}
      round(t("2026-12-16 14:05"))
      assert_equal [ [ t("2026-12-16 12:00"), t("2026-12-16 14:00") ] ], busy, "deleted meanwhile: only what is over stays"
    end
  end
end
